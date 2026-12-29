#!/usr/bin/env python3
"""HC Webhook verisini alir, SQLite'a yazar ve kasaya gunluk saglik notu uretir."""
import gzip, hmac, json, os, sqlite3, subprocess, sys, time
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

# Servis 'python3 -I' ile çalışır; betiğin klasörü yola kendiliğinden girmez.
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import puan
try:
    import eklenti        # isteğe bağlı: kur(), satirlar(gun), get(isleyici, yol, sorgu), post(isleyici, yol); yoksa atlanır
except ImportError:
    eklenti = None

HOME = os.path.expanduser('~')
DATA = os.path.join(HOME, 'saglik')
DB = os.path.join(DATA, 'veri.db')
RAW = os.path.join(DATA, 'ham')

AYAR = {'saat_dilimi': 'Europe/Istanbul', 'kasa': os.path.join(DATA, 'kasa'), 'not_yolu': 'notes/saglik',
        'kalkis': '07:00', 'yas': 30, 'kaynak_not': None, 'kaynaklar': ['nl.appyhapps.healthsync']}
if os.path.exists(os.path.join(DATA, 'ayar.json')):
    with open(os.path.join(DATA, 'ayar.json')) as f:
        AYAR.update(json.load(f))
TZ = ZoneInfo(AYAR['saat_dilimi'])
NOT_YOLU = AYAR['not_yolu'].strip('/')      # kasa içindeki yol; notlar arası bağlantılarda da kullanılır
NOTES = os.path.join(os.path.expanduser(AYAR['kasa']), NOT_YOLU)
KALKIS = AYAR['kalkis']                     # hedef kalkış
KEY = open(os.path.join(DATA, 'anahtar')).read().strip()
PORT = int(os.environ.get('SAGLIK_PORT', '8787'))
MAX_BODY = 20 * 1024 * 1024

# Health Connect uyku evresi kodları (SleepSessionRecord.STAGE_TYPE_*) ve adları
UYKU = {'0': 'bilinmiyor', '1': 'uyanık', '2': 'uyku', '3': 'yatak dışı', '4': 'hafif', '5': 'derin', '6': 'REM', '7': 'yatakta uyanık',
'STAGE_TYPE_DEEP': 'derin', 'STAGE_TYPE_LIGHT': 'hafif', 'STAGE_TYPE_REM': 'REM',
        'STAGE_TYPE_AWAKE': 'uyanık', 'STAGE_TYPE_SLEEPING': 'uyku', 'STAGE_TYPE_OUT_OF_BED': 'yatak dışı',
        'STAGE_TYPE_AWAKE_IN_BED': 'yatakta uyanık', 'STAGE_TYPE_UNKNOWN': 'bilinmiyor'}


# Yalnız ayar.json'daki kaynaklar (varsayılan: Health Sync) kabul edilir; aynı adımı iki uygulama yazarsa çift sayılmasın.
# Elenenler sayılır: 'alici.py kaynaklar' başka bir saati bağlarken paket adını bulmaya yarar.
# Kaynağı olmayan toplu (aggregate) kayıtlar süzülemez; onlar için telefonun kendi sağlık uygulamasının Health Connect yazma izni kapatılmalı.
IZINLI_KAYNAK = set(AYAR['kaynaklar'])


def db():
    c = sqlite3.connect(DB)
    c.execute('CREATE TABLE IF NOT EXISTS kayit (anahtar TEXT PRIMARY KEY, tur TEXT, gun TEXT, kid TEXT, veri TEXT)')
    c.execute('CREATE TABLE IF NOT EXISTS geri (gun TEXT, kaynak TEXT, deger INTEGER, zaman TEXT, PRIMARY KEY (gun, kaynak))')
    c.execute('CREATE TABLE IF NOT EXISTS puan_gun (gun TEXT PRIMARY KEY, bilesen TEXT)')
    c.execute('CREATE TABLE IF NOT EXISTS elenen (kaynak TEXT, tur TEXT, sayi INTEGER, son TEXT, PRIMARY KEY (kaynak, tur))')
    c.execute('CREATE INDEX IF NOT EXISTS kayit_gun ON kayit (gun)')
    c.execute('CREATE INDEX IF NOT EXISTS kayit_kid ON kayit (kid)')
    return c


def zaman(s):
    if not s:
        return None
    t = datetime.fromisoformat(s.replace('Z', '+00:00'))
    if t.tzinfo is None:
        t = t.replace(tzinfo=timezone.utc)
    return t.astimezone(TZ)


def kayit_zamani(tur, r):
    if tur == 'sleep':
        return zaman(r.get('session_end_time'))
    return zaman(r.get('start_time') or r.get('time') or r.get('session_end_time'))


def kayit_anahtari(tur, r):
    kid = (r.get('metadata') or {}).get('id')
    if kid and 'avg' not in r and 'avg_delta_celsius' not in r:
        return tur + '|id|' + kid, kid
    t = r.get('start_time') or r.get('time') or r.get('session_end_time') or json.dumps(r, sort_keys=True)
    return tur + '|t|' + t, None


def isle(payload):
    gunler = set()
    c = db()
    with c:
        for tur, liste in payload.items():
            if tur in ('timestamp', 'app_version', 'timezone') or not isinstance(liste, list):
                continue
            if tur == 'deleted':
                for d in liste:
                    for (gun,) in c.execute('SELECT gun FROM kayit WHERE kid = ?', (d.get('id'),)):
                        gunler.add(gun)
                    c.execute('DELETE FROM kayit WHERE kid = ?', (d.get('id'),))
                continue
            for r in liste:
                if not isinstance(r, dict):
                    continue
                kaynak = (r.get('metadata') or {}).get('data_origin')
                if kaynak and kaynak not in IZINLI_KAYNAK:
                    c.execute('INSERT INTO elenen VALUES (?, ?, 1, ?) ON CONFLICT (kaynak, tur) DO UPDATE SET sayi = sayi + 1, son = excluded.son',
                              (str(kaynak)[:200], tur, datetime.now(TZ).isoformat(timespec='minutes')))
                    continue
                t = kayit_zamani(tur, r)
                if t is None:
                    continue
                gun = t.date().isoformat()
                anahtar, kid = kayit_anahtari(tur, r)
                c.execute('INSERT OR REPLACE INTO kayit VALUES (?, ?, ?, ?, ?)',
                          (anahtar, tur, gun, kid, json.dumps(r, ensure_ascii=False)))
                gunler.add(gun)
    c.close()
    for gun in sorted(gunler):
        not_yaz(gun)
    haftalar = {}
    for gun in sorted(gunler):
        haftalar[hafta_gunleri(gun)[0]] = gun
    for gun in haftalar.values():
        hafta_yaz(gun)
    if gunler:
        durum_yaz()
    return gunler


def sure(sn):
    sn = int(round(sn))
    s, d = divmod(sn // 60, 60)
    return f'{s} sa {d} dk' if s else f'{d} dk'


def ort(xs):
    return sum(xs) / len(xs) if xs else None


def seri(kayitlar, alan, ort_alan='avg'):
    degerler, minler, maksler = [], [], []
    for r in kayitlar:
        if ort_alan in r:
            degerler.append(r[ort_alan]); minler.append(r.get('min', r[ort_alan])); maksler.append(r.get('max', r[ort_alan]))
        elif alan in r:
            degerler.append(r[alan]); minler.append(r[alan]); maksler.append(r[alan])
    if not degerler:
        return None
    return ort(degerler), min(minler), max(maksler)


# Health Connect egzersiz türü kodları (ExerciseSessionRecord.EXERCISE_TYPE_*)
EGZERSIZ = {'0': 'other workout', '2': 'badminton', '5': 'basketball', '8': 'biking', '9': 'biking stationary',
            '13': 'calisthenics', '16': 'dancing', '25': 'elliptical', '33': 'guided breathing', '36': 'high intensity interval training',
            '37': 'hiking', '44': 'martial arts', '48': 'pilates', '53': 'rowing', '54': 'rowing machine', '56': 'running',
            '57': 'running treadmill', '64': 'soccer', '68': 'stair climbing', '69': 'stair climbing machine',
            '70': 'strength training', '71': 'stretching', '73': 'swimming open water', '74': 'swimming pool',
            '75': 'table tennis', '76': 'tennis', '78': 'volleyball', '79': 'walking', '81': 'weightlifting', '83': 'yoga'}

EGZERSIZ_TR = {'other workout': 'antrenman', 'walking': 'yürüyüş', 'running': 'koşu', 'biking': 'bisiklet',
               'biking stationary': 'sabit bisiklet', 'strength training': 'kuvvet antrenmanı', 'weightlifting': 'ağırlık',
               'yoga': 'yoga', 'stretching': 'esneme', 'hiking': 'doğa yürüyüşü', 'running treadmill': 'koşu bandı',
               'swimming pool': 'havuzda yüzme', 'soccer': 'futbol', 'basketball': 'basketbol', 'elliptical': 'eliptik',
               'high intensity interval training': 'HIIT', 'calisthenics': 'kalistenik', 'stair climbing': 'merdiven'}


def egzersiz_adi(t):
    t = str(t).replace('EXERCISE_TYPE_', '')
    return EGZERSIZ.get(t, t.replace('_', ' ').lower())


def gun_turleri(c, gun):
    turler = defaultdict(list)
    for tur, veri in c.execute('SELECT tur, veri FROM kayit WHERE gun = ?', (gun,)):
        turler[tur].append(json.loads(veri))
    # Aynı gün için saatten ham kayıt (kaynaklı) varsa, kaynağı belirsiz günlük toplamı yok say: çift sayılmasın.
    for tur, liste in turler.items():
        if any((r.get('metadata') or {}).get('data_origin') for r in liste):
            turler[tur] = [r for r in liste if (r.get('metadata') or {}).get('data_origin')]
        elif tur in ('steps', 'distance', 'active_calories', 'total_calories') and len(liste) > 1:
            # Yalnız kaynaksız toplamlar varsa birbirinin üstüne binen pencerelerdir: en büyüğünü (en geniş aralığı) al.
            turler[tur] = [max(liste, key=lambda r: r.get('count') or r.get('meters') or r.get('calories') or 0)]
    if turler.get('sleep'):
        # Gece yarısından önce başlayan uykunun ölçümleri önceki günün kayıtlarında durur.
        dun = (datetime.fromisoformat(gun).date() - timedelta(days=1)).isoformat()
        for tur in GECE_TURLERI:
            turler['_dun_' + tur] = [json.loads(v) for (v,) in c.execute(
                'SELECT veri FROM kayit WHERE gun = ? AND tur = ?', (dun, tur))]
    return turler


GECE_TURLERI = {'heart_rate_variability': 'rmssd_millis', 'heart_rate': 'bpm', 'body_temperature': 'celsius'}


def uyku_araliklari(turler):
    return sorted((zaman(r['session_end_time']) - timedelta(seconds=r.get('duration_seconds', 0)), zaman(r['session_end_time']))
                  for r in turler['sleep'] if r.get('session_end_time'))


def gece_olcum(turler, tur):
    """Yalnız uyku sırasında alınan ölçümler; gündüz ölçümleri puanı gün içinde kaydırmasın."""
    araliklar, olcum = uyku_araliklari(turler), {}
    for r in turler[tur] + turler.get('_dun_' + tur, []):
        t, v = zaman(r.get('time')), r.get(GECE_TURLERI[tur])
        if t and v and any(a <= t <= b for a, b in araliklar):
            olcum[t] = v
    return list(olcum.values())


def ana_uyku(turler):
    """Gecenin asıl uykusu: arası 90 dakikadan kısa parçalar tek uyku sayılır, en uzunu seçilir."""
    bloklar = []
    for a, b in uyku_araliklari(turler):
        if bloklar and a - bloklar[-1][1] <= timedelta(minutes=90):
            bloklar[-1] = (bloklar[-1][0], max(b, bloklar[-1][1]))
        else:
            bloklar.append((a, b))
    return max(bloklar, key=lambda x: x[1] - x[0]) if bloklar else None


def gun_ozeti(turler, gun):
    o = {'gun': gun}
    if turler['steps']:
        o['adim'] = sum(r.get('count', 0) for r in turler['steps'])
        saatlik = [0] * 24
        var = False
        for r in turler['steps']:
            t, b = zaman(r.get('start_time')), zaman(r.get('end_time'))
            if t and b and (b - t) <= timedelta(hours=2):
                saatlik[t.hour] += r.get('count', 0)
                var = True
        if var:
            o['adim_saatlik'] = saatlik
    if turler['distance']:
        o['mesafe_km'] = round(sum(r.get('meters', 0) for r in turler['distance']) / 1000, 2)
    if turler['active_calories']:
        o['aktif_kcal'] = round(sum(r.get('calories', 0) for r in turler['active_calories']))
    if turler['total_calories']:
        o['toplam_kcal'] = round(sum(r.get('calories', 0) for r in turler['total_calories']))
    if turler['sleep']:
        ana = ana_uyku(turler)
        o['uyku_dk'] = round(sum(x.get('duration_seconds', 0) for x in turler['sleep']) / 60)
        if ana:
            o['uyku_bas'], o['uyku_bit'] = ana[0].isoformat(), ana[1].isoformat()
        evre = defaultdict(int)
        for x in turler['sleep']:
            for e in x.get('stages') or []:
                evre[UYKU.get(str(e.get('stage')), 'diger')] += round(e.get('duration_seconds', 0) / 60)
        if evre:
            o['uyku_evre'] = dict(evre)
            # Oturum süresi yatakta uyanık geçen dakikaları da içerir; uyku süresinden düşülür.
            o['uyku_dk'] -= sum(evre.get(k, 0) for k in ('uyanık', 'yatakta uyanık', 'yatak dışı'))
        hrv_g, nabiz_g = gece_olcum(turler, 'heart_rate_variability'), gece_olcum(turler, 'heart_rate')
        sic_g = sorted(v for v in gece_olcum(turler, 'body_temperature') if 28 <= v <= 42)
        if len(hrv_g) >= 6:
            o['hrv_gece'] = round(ort(hrv_g), 1)
        if len(nabiz_g) >= 3:
            o['nabiz_gece'], o['nabiz_gece_n'] = round(ort(nabiz_g), 1), len(nabiz_g)
        if len(sic_g) >= 20:
            o['sicaklik_gece'] = round(sic_g[len(sic_g) // 2], 2)
    hr = seri(turler['heart_rate'], 'bpm')
    if hr:
        o['nabiz_ort'], o['nabiz_min'], o['nabiz_max'] = round(hr[0]), round(hr[1]), round(hr[2])
        nokta = defaultdict(list)
        for r in turler['heart_rate']:
            t = zaman(r.get('time'))
            v = r.get('avg', r.get('bpm'))
            if t and v:
                nokta[t.replace(minute=(t.minute // 15) * 15, second=0, microsecond=0).isoformat()].append(v)
        o['nabiz_seri'] = [{'t': k, 'v': round(ort(v))} for k, v in sorted(nokta.items())]
    if turler['resting_heart_rate']:
        o['dinlenme'] = round(ort([r['bpm'] for r in turler['resting_heart_rate'] if 'bpm' in r]))
    hrv = seri(turler['heart_rate_variability'], 'rmssd_millis')
    if hrv:
        o['hrv'] = round(hrv[0])
    spo2 = seri(turler['oxygen_saturation'], 'percentage')
    if spo2:
        o['spo2'] = round(spo2[0])
    if turler['exercise']:
        o['antrenman'] = [{'tur': egzersiz_adi(r.get('type', '')),
                           'bas': r.get('start_time'), 'dk': round(r.get('duration_seconds', 0) / 60),
                           'km': round(r.get('distance_meters', 0) / 1000, 2) if r.get('distance_meters') else None,
                           'nabiz': r.get('avg_heart_rate_bpm')} for r in sorted(turler['exercise'], key=lambda r: r.get('start_time', ''))]
    if turler['floors_climbed']:
        o['kat'] = round(sum(r.get('floors', 0) for r in turler['floors_climbed']))
    if turler['weight']:
        o['kilo'] = turler['weight'][-1].get('kilograms')
    # Aktif dakika (sarı halka): nabız, dinlenme ile maksimum arasındaki farkın %40'ını geçtiği uyanık dakikalar
    # (Fitbit'in 'fat burn' eşiği, Karvonen yöntemi); kayıtlı antrenman süresi daha uzunsa o kullanılır.
    maks = 208 - 0.7 * AYAR['yas']
    dinlenme = o.get('dinlenme') or (o.get('nabiz_min', 60) + 5)
    esik = dinlenme + 0.4 * (maks - dinlenme)
    uyku_bas = zaman(o.get('uyku_bas')) if o.get('uyku_bas') else None
    uyku_bit = zaman(o.get('uyku_bit')) if o.get('uyku_bit') else None
    nabiz = sorted(((zaman(r.get('time')), r.get('avg', r.get('bpm'))) for r in turler['heart_rate']), key=lambda x: x[0] or datetime.min.replace(tzinfo=TZ))
    nabiz = [(t, v) for t, v in nabiz if t is not None and v]
    aktif_sn = 0
    for i, (t, v) in enumerate(nabiz):
        if v < esik or (uyku_bas and uyku_bit and uyku_bas <= t <= uyku_bit):
            continue
        sonraki = nabiz[i + 1][0] if i + 1 < len(nabiz) else t + timedelta(minutes=1)
        aktif_sn += min(max((sonraki - t).total_seconds(), 60), 180)
    ant_dk = sum(round(r.get('duration_seconds', 0) / 60) for r in turler['exercise'])
    if nabiz or ant_dk:
        o['aktif_dk'] = max(round(aktif_sn / 60), ant_dk)
        o['aktif_esik'] = round(esik)
    sic = [(zaman(r.get('time')), r.get('celsius')) for r in turler['body_temperature'] if r.get('celsius') is not None]
    sic = [(t, v) for t, v in sic if t is not None and 28 <= v <= 42]
    if sic:
        degerler = [v for _, v in sic]
        o['sicaklik'] = round(sum(degerler) / len(degerler), 2)
        o['sicaklik_min'] = round(min(degerler), 2)
        o['sicaklik_max'] = round(max(degerler), 2)
        kova = defaultdict(list)
        for t, v in sic:
            kova[t.replace(minute=(t.minute // 15) * 15, second=0, microsecond=0).isoformat()].append(v)
        o['sicaklik_seri'] = [{'t': k, 'v': round(sum(v) / len(v), 2)} for k, v in sorted(kova.items())]
    return o


def kaynaklari_yaz():
    """Hangi uygulamadan hangi veri türü geliyor: kabul edilenler ve elenenler."""
    c = db()
    alinan = defaultdict(set)
    for tur, veri in c.execute('SELECT tur, veri FROM kayit'):
        k = (json.loads(veri).get('metadata') or {}).get('data_origin')
        alinan[k or '(kaynağı belirsiz)'].add(tur)
    print('Alınan:')
    for k in sorted(alinan):
        print(f"  {k}: {', '.join(sorted(alinan[k]))}")
    print("Elenen (almak için ayar.json içindeki 'kaynaklar' listesine ekle):")
    elenen = defaultdict(list)
    for k, tur in c.execute('SELECT kaynak, tur FROM elenen ORDER BY kaynak, tur'):
        elenen[k].append(tur)
    for k, turler in elenen.items():
        if k not in IZINLI_KAYNAK:
            print(f"  {k}: {', '.join(turler)}")
    c.close()


def ozetler(c, bitis, n):
    return [gun_ozeti(gun_turleri(c, g), g) for g in ((bitis - timedelta(days=i)).isoformat() for i in range(n - 1, -1, -1))]


def etiketler(c):
    """Geri bildirimler, o günün puan bileşenleriyle: [(gun, kaynak, deger, bilesen_json)]."""
    return [tuple(r) for r in c.execute(
        'SELECT g.gun, g.kaynak, g.deger, p.bilesen FROM geri g JOIN puan_gun p ON p.gun = g.gun ORDER BY g.gun, g.kaynak')]


def puanla(c, o, onceki, et=None):
    puan.puanla(o, onceki, puan.model(etiketler(c) if et is None else et, o['gun']))
    g = dict(c.execute('SELECT kaynak, deger FROM geri WHERE gun = ?', (o['gun'],)))
    if g:
        o['geri'] = g
    return o


def geri_kaydet(gun, kaynak, deger):
    """Kullanıcının hissi (1-5) ya da Huawei puanı (0-100). Hatalı girdi ValueError verir."""
    if kaynak not in puan.KAYNAKLAR or isinstance(deger, bool) or not isinstance(deger, int):
        raise ValueError('kaynak ya da değer')
    alt, ust = puan.KAYNAKLAR[kaynak]
    if not alt <= deger <= ust or not isinstance(gun, str) or datetime.strptime(gun, '%Y-%m-%d').date() > datetime.now(TZ).date():
        raise ValueError('aralık dışı')
    c = db()
    with c:
        c.execute('INSERT OR REPLACE INTO geri VALUES (?, ?, ?, ?)', (gun, kaynak, deger, datetime.now(TZ).isoformat()))
    c.close()
    not_yaz(gun)
    durum_yaz()


def ozet(gun_sayisi):
    bugun = datetime.now(TZ).date()
    c = db()
    tum = ozetler(c, bugun, gun_sayisi + 30)
    gunler = tum[30:]
    et = etiketler(c)
    for i, o in enumerate(gunler):
        puanla(c, o, tum[i:i + 30], et)
    son = c.execute('SELECT MAX(rowid) FROM kayit').fetchone()[0]
    c.close()
    return {'olusturma': datetime.now(TZ).isoformat(), 'kayit_var': son is not None, 'gunler': gunler}


GUN_ADI = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar']


def hafta_gunleri(gun):
    d = datetime.fromisoformat(gun).date()
    pzt = d - timedelta(days=d.weekday())
    return [(pzt + timedelta(days=i)).isoformat() for i in range(7)]


def bicim_sayi(n):
    return f'{int(n):,}'.replace(',', '.')


def puan_hucreleri(o):
    h, k = o.get('hazirlik'), o.get('skor') or {}
    y = k.get('yuk')
    return ' | '.join([str(h['puan']) if h else '–', str(k['uyku']) if k.get('uyku') is not None else '–',
                       str(y).replace('.', ',') if y is not None else '–'])


DURUM_BASLIK = """---
{
  "kind": "fact",
  "title": "Sağlık durumu (güncel puanlar)",
  "project": "saglik-verisi",
  "status": "active",
  "visibility": "internal",
  "aliases": ["bugün nasılım", "toparlanma", "hazırlık puanı", "uyku borcu", "uykum nasıl", "yorgunum", "bugün spora gideyim mi", "antrenman yapayım mı", "kaçta yatayım", "sağlık puanım"]
}
---
"""


def ogrenme_yazisi(m):
    vir = lambda x: str(x).replace('.', ',')
    if m['etkin']:
        return f"{m['geri_gun']} günlük geri bildirimle ağırlıklar sana göre ayarlı; görmediği günlerde ortalama sapma {vir(m['hata_once'])} puandan {vir(m['hata_sonra'])} puana indi."
    if m['geri_gun'] < m['gerek_gun']:
        return f"{m['geri_gun']}/{m['gerek_gun']} günlük geri bildirim var; o sayıya kadar başlangıç ağırlıkları geçerli. Kaynak: Mac kartındaki \"Bugün nasılsın?\" (1–5) ya da Huawei puanı."
    return f"{m['geri_gun']} günlük geri bildirim var ama ağırlık değiştirmek henüz daha iyi tahmin vermiyor; başlangıç ağırlıkları geçerli."


def durum_yaz():
    """İkinci beynin güne dair konuşurken okuduğu tek sayfa: son puanlar, borç, bu gecenin hedefi, 7 günlük gidiş."""
    c = db()
    tum = ozetler(c, datetime.now(TZ).date(), 44)
    et = etiketler(c)
    for i, o in enumerate(tum[30:]):
        puanla(c, o, tum[i:i + 30], et)
    c.close()
    gunler = tum[30:]
    bugun = gunler[-1]
    son = next((o for o in reversed(gunler) if o.get('hazirlik')), None)
    if not son:
        return
    h, k = son['hazirlik'], son['skor']
    s = [f'# Sağlık durumu · {son["gun"]}', '',
         '> Sunucu her yeni saat verisinde yeniden yazar; elle düzenleme. Tıbbi ölçüm değil, kendi ortalamana göre yön göstergesi.', '']
    if son is not bugun:
        s += [f'- **Dikkat:** bugünün ({bugun["gun"]}) uyku verisi henüz yok; aşağıdaki toparlanma ve uyku {son["gun"]} gününe ait.', '']
    s += ['## Puanlar', f'- Toparlanma: **{h["puan"]} / 100 · {h["durum"]}**']
    if k.get('uyku') is not None:
        s.append(f'- Uyku: **{k["uyku"]} / 100** ({sure(son["uyku_dk"] * 60)} uyku, ihtiyaç {sure(k["ihtiyac_dk"] * 60)})')
    y = (bugun.get('skor') or {}).get('yuk')
    if y is not None:
        s.append(f'- Bugünkü yük: **{y} / 21** ({puan.yuk_adi(y)}; kaloriden tahmin, saatte başlatılmayan ağırlık antrenmanını eksik gösterir)'.replace('.', ','))
    b = h['bilesen']
    ad = {'hrv': 'gece HRV', 'dinlenme': 'gece nabzı', 'sicaklik': 'gece sıcaklığı', 'uyku': 'uyku süresi', 'kalite': 'uyku kalitesi', 'yuk': 'önceki günün yükü'}
    dusuk = [ad[x] for x in sorted(b, key=b.get) if b[x] < 50]
    s.append('- Puanı aşağı çeken: ' + (', '.join(dusuk) if dusuk else 'belirgin bir şey yok'))

    if b.get('sicaklik', 100) < 40 and b.get('dinlenme', 100) < 40:
        s.append('- Gece sıcaklığın ve gece nabzın birlikte kendi ortalamanın belirgin üstünde; bugün yüklenme, nasıl hissettiğine bak.')
    s.append('- Öğrenme: ' + ogrenme_yazisi(h['ogrenme']))

    p = h['puan']
    hedef = 'yüksek yük kaldırır (12–16)' if p >= 80 else 'orta yük (8–12)' if p >= 65 else 'hafif–orta yük (5–9); ağırlıkta rekor deneme' if p >= 45 else 'hafif gün (5 altı); yürüyüş yeter'
    s += ['', '## Ne yapmalı', f'- Önerilen yük: {hedef}.']
    gerek = puan.ihtiyac(gunler, y)
    kalk = int(KALKIS[:2]) * 60 + int(KALKIS[3:])
    def saat(dk):
        return f'{dk % 1440 // 60:02d}:{dk % 60:02d}'
    s.append(f'- Uyku borcu (son {puan.BORC_GECE} gece): **{sure(puan.borc(gunler) * 60)}**. Sıradaki gece ihtiyaç {sure(gerek * 60)}: {KALKIS} kalkış için {saat(kalk - gerek)}\'te uyumuş olmak gerekir; 7,5 saat için en geç {saat(kalk - 450)}.')

    s += ['', '## Son 7 gün', '', '| Gün | Toparlanma | Uyku puanı | Yük | Uyku | Yatış | Gece HRV |', '|---|---|---|---|---|---|---|']
    for o in gunler[-7:]:
        yatis = o['uyku_bas'][11:16] if o.get('uyku_bas') else '–'
        s.append(f'| [[{NOT_YOLU}/{o["gun"]}\\|{o["gun"][5:]}]] | {puan_hucreleri(o)} | {sure(o["uyku_dk"] * 60) if o.get("uyku_dk") else "–"} | {yatis} | {str(round(o["hrv_gece"])) + " ms" if o.get("hrv_gece") else "–"} |')
    s += ['', f'Hesap ve sınırlar: [[{AYAR["kaynak_not"]}]]'] if AYAR['kaynak_not'] else []
    s += ['', f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_']
    yol = os.path.join(NOTES, 'durum.md')
    with open(yol + '.tmp', 'w') as f:
        f.write(DURUM_BASLIK + '\n'.join(s) + '\n')
    os.replace(yol + '.tmp', yol)


def hafta_yaz(gun):
    bugun = datetime.now(TZ).date().isoformat()
    gunler = [g for g in hafta_gunleri(gun) if g <= bugun]
    onceki = hafta_gunleri((datetime.fromisoformat(gun).date() - timedelta(days=7)).isoformat())
    c = db()
    tum = ozetler(c, datetime.fromisoformat(gunler[-1]).date(), len(gunler) + 30)
    et = etiketler(c)
    bu = [puanla(c, o, tum[i:i + 30], et) for i, o in enumerate(tum[30:])]
    gecen = [gun_ozeti(gun_turleri(c, g), g) for g in onceki]
    c.close()
    if not any(len(o) > 1 for o in bu):
        return
    yil, hf, _ = datetime.fromisoformat(gunler[0]).date().isocalendar()
    yol = os.path.join(NOTES, f'hafta-{yil}-W{hf:02d}.md')

    def alan(liste, k):
        return [o[k] for o in liste if o.get(k) is not None]

    tam = [o for o in bu if o['gun'] < bugun]
    adim, adim_g = alan(tam, 'adim'), alan(gecen, 'adim')
    uyku, uyku_g = alan(bu, 'uyku_dk'), alan(gecen, 'uyku_dk')
    dinl, dinl_g = alan(bu, 'dinlenme'), alan(gecen, 'dinlenme')
    hrv = alan(bu, 'hrv')
    spo2 = alan(bu, 'spo2')
    ant = [a for o in bu for a in (o.get('antrenman') or [])]
    ant_dk = sum(a.get('dk') or 0 for a in ant)

    s = [f'# Sağlık haftası · {yil}-W{hf:02d} ({gunler[0]} – {hafta_gunleri(gun)[-1]})', '',
         '> Sunucu her yeni veride otomatik yeniden yazar; elle düzenleme. Günlük ayrıntılar aşağıdaki gün notlarında.', '']

    s.append('## Özet')
    if not tam:
        s.append('- Hafta bugün başladı; adım karşılaştırmaları gün bitince görünecek. Geçen haftanın tam raporu bir önceki hafta notunda.')
    if adim:
        satir = f'- Adım: toplam **{bicim_sayi(sum(adim))}**, günlük ortalama **{bicim_sayi(sum(adim) / len(adim))}**'
        if adim_g:
            fark = (sum(adim) / len(adim) - sum(adim_g) / len(adim_g)) / max(sum(adim_g) / len(adim_g), 1) * 100
            satir += f' (geçen haftaya göre {fark:+.0f}%)'
        s.append(satir)
        s.append(f'- 10.000 adımı geçen gün: {sum(1 for a in adim if a >= 10000)} / {len(adim)} tamamlanan gün')
    if uyku:
        satir = f'- Uyku: gecelik ortalama **{sure(sum(uyku) / len(uyku) * 60)}**, en kısa {sure(min(uyku) * 60)}, en uzun {sure(max(uyku) * 60)}'
        if uyku_g:
            satir += f' (geçen hafta ort. {sure(sum(uyku_g) / len(uyku_g) * 60)})'
        s.append(satir)
        borc = sum(max(480 - u, 0) for u in uyku)
        if borc:
            s.append(f'- 8 saat hedefe göre haftalık uyku açığı: {sure(borc * 60)}')
    if dinl:
        satir = f'- Dinlenme nabzı: ortalama **{sum(dinl) / len(dinl):.0f} bpm**'
        if dinl_g:
            satir += f' (geçen hafta {sum(dinl_g) / len(dinl_g):.0f})'
        s.append(satir)
    if hrv:
        s.append(f'- HRV: ortalama {sum(hrv) / len(hrv):.0f} ms')
    top = [o['hazirlik']['puan'] for o in bu if o.get('hazirlik')]
    if top:
        s.append(f'- Toparlanma: ortalama **{sum(top) / len(top):.0f} / 100**, en düşük {min(top)}, en yüksek {max(top)}')
    if spo2:
        s.append(f'- Kan oksijeni: ortalama %{sum(spo2) / len(spo2):.0f}')
    saat_var = any(o.get('uyku_dk') or o.get('nabiz_ort') for o in bu + gecen)
    if saat_var:
        s.append(f'- Antrenman: {len(ant)} seans, toplam {ant_dk} dk (DSÖ önerisi haftada 150 dk)')
    else:
        s.append('- Uyku, nabız ve antrenman saat bağlanınca eklenecek; şimdilik yalnız telefon adımları var.')
    s.append('')

    gozlem = []
    if len(adim) >= 2:
        en = max((o for o in tam if o.get('adim') is not None), key=lambda o: o['adim'])
        dus = min((o for o in tam if o.get('adim') is not None), key=lambda o: o['adim'])
        gozlem.append(f'En hareketli gün {GUN_ADI[datetime.fromisoformat(en["gun"]).weekday()]} ({bicim_sayi(en["adim"])} adım), en durgun gün {GUN_ADI[datetime.fromisoformat(dus["gun"]).weekday()]} ({bicim_sayi(dus["adim"])}).')
    if uyku and len(uyku) >= 3:
        if sum(uyku) / len(uyku) < 420:
            gozlem.append('Ortalama uyku 7 saatin altında; önümüzdeki hafta yatışı 30–45 dakika öne çekmek dikkat ve hafıza için en büyük kazanç olur.')
        bas = []
        for o in bu:
            if o.get('uyku_bas'):
                t = datetime.fromisoformat(o['uyku_bas'])
                h = t.hour + t.minute / 60
                bas.append(h + 24 if h < 12 else h)
        if len(bas) >= 3 and max(bas) - min(bas) >= 2:
            gozlem.append(f'Yatış saati hafta içinde {sure((max(bas) - min(bas)) * 3600)} oynadı; sabit saat uykuya dalmayı hızlandırır.')
    if dinl and dinl_g and sum(dinl) / len(dinl) - sum(dinl_g) / len(dinl_g) >= 3:
        gozlem.append('Dinlenme nabzı geçen haftaya göre yükseldi: yorgunluk, stres ya da az uyku işareti olabilir; bu hafta 1–2 hafif gün ekle.')
    elif dinl and dinl_g and sum(dinl) / len(dinl) - sum(dinl_g) / len(dinl_g) <= -3:
        gozlem.append('Dinlenme nabzı geçen haftaya göre düştü: kondisyon için iyi işaret.')
    if not tam or not saat_var:
        pass
    elif ant_dk < 150:
        gozlem.append(f'Haftalık hareket önerisine {150 - ant_dk} dk eksik; 30 dakikalık tempolu yürüyüşler de sayılır.')
    else:
        gozlem.append('Haftalık 150 dakika hareket hedefi tamam.')
    if gozlem:
        s += ['## Gözlemler'] + [f'- {g}' for g in gozlem] + ['']

    s += ['## Günler', '', '| Gün | Toparlanma | Uyku puanı | Yük | Adım | Uyku | Dinlenme | Antrenman |', '|---|---|---|---|---|---|---|---|']
    for o in bu:
        ad = GUN_ADI[datetime.fromisoformat(o['gun']).weekday()]
        dk = sum(a.get('dk') or 0 for a in (o.get('antrenman') or []))
        s.append(f'| [[{NOT_YOLU}/{o["gun"]}\\|{ad}]] | {puan_hucreleri(o)} | {bicim_sayi(o["adim"]) if o.get("adim") is not None else "–"} | '
                 f'{sure(o["uyku_dk"] * 60) if o.get("uyku_dk") else "–"} | {str(o["dinlenme"]) + " bpm" if o.get("dinlenme") else "–"} | '
                 f'{str(dk) + " dk" if dk else "–"} |')
    s += ['', f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_']
    os.makedirs(NOTES, exist_ok=True)
    gecici = yol + '.tmp'
    with open(gecici, 'w') as f:
        f.write('\n'.join(s) + '\n')
    os.replace(gecici, yol)


def not_yaz(gun):
    c = db()
    turler = gun_turleri(c, gun)
    c.close()
    os.makedirs(NOTES, exist_ok=True)
    yol = os.path.join(NOTES, gun + '.md')
    if not turler:
        if os.path.exists(yol):
            os.remove(yol)
        return

    s = [f'# Sağlık · {gun}', '',
         '> Saatten otomatik gelir (Huawei Health → Health Connect → HC Webhook → sunucu). Elle düzenleme; her eşitlemede yeniden yazılır.', '']

    c2 = db()
    tum = ozetler(c2, datetime.fromisoformat(gun).date(), 31)
    x = puan.bilesenler(tum[-1], tum[:-1])
    with c2:   # öğrenmenin girdisi: günün ağırlıksız bileşenleri
        if x:
            c2.execute('INSERT OR REPLACE INTO puan_gun VALUES (?, ?)', (gun, json.dumps(x, sort_keys=True)))
        else:
            c2.execute('DELETE FROM puan_gun WHERE gun = ?', (gun,))
    puanla(c2, tum[-1], tum[:-1])
    c2.close()
    h, sk = tum[-1].get('hazirlik'), tum[-1].get('skor')
    if h:
        ad = {'hrv': 'gece HRV', 'dinlenme': 'gece nabzı', 'sicaklik': 'gece sıcaklığı', 'uyku': 'uyku süresi', 'kalite': 'uyku kalitesi', 'yuk': 'dünkü yük'}
        s += ['## Puanlar', f"- Toparlanma: **{h['puan']} / 100 · {h['durum']}**",
              '- Toparlanma bileşenleri: ' + ', '.join(f"{ad[k]} {v}" for k, v in h['bilesen'].items())]
        if h['kalibre_gun'] < puan.TABAN_GUN:
            s.append(f"- Gece HRV'si, nabzı ve sıcaklığı için kişisel taban oluşuyor ({h['kalibre_gun']}/{puan.TABAN_GUN} gün); o zamana dek skor yalnız uykuya ve yüke dayanıyor.")
    if sk and sk['uyku'] is not None:
        s.append(f"- Uyku: **{sk['uyku']} / 100** ({sure(tum[-1]['uyku_dk'] * 60)} uyku, ihtiyaç {sure(sk['ihtiyac_dk'] * 60)}); uyku borcu {sure(sk['borc_dk'] * 60)}")
    if sk and sk['yuk'] is not None:
        s += ([] if h else ['## Puanlar']) + [f"- Yük: **{sk['yuk']} / 21** ({puan.yuk_adi(sk['yuk'])}, aktif kaloriden tahmin)".replace('.', ',')]
    if h or sk:
        s.append('')

    hareket = []
    if turler['steps']:
        hareket.append(f"- Adım: **{sum(r.get('count', 0) for r in turler['steps']):,}**".replace(',', '.'))
    if turler['distance']:
        hareket.append(f"- Mesafe: {sum(r.get('meters', 0) for r in turler['distance']) / 1000:.2f} km")
    if turler['active_calories']:
        hareket.append(f"- Aktif kalori: {sum(r.get('calories', 0) for r in turler['active_calories']):.0f} kcal")
    if turler['total_calories']:
        hareket.append(f"- Toplam kalori: {sum(r.get('calories', 0) for r in turler['total_calories']):.0f} kcal")
    if turler['floors_climbed']:
        hareket.append(f"- Çıkılan kat: {sum(r.get('floors', 0) for r in turler['floors_climbed']):.0f}")
    if hareket:
        s += ['## Hareket'] + hareket + ['']

    if turler['sleep']:
        s.append('## Uyku (bu sabah biten)')
        for r in sorted(turler['sleep'], key=lambda r: r.get('session_end_time', '')):
            bit = zaman(r.get('session_end_time'))
            basla = bit - timedelta(seconds=r.get('duration_seconds', 0)) if bit else None
            satir = f"- {basla:%H:%M} → {bit:%H:%M}, toplam **{sure(r.get('duration_seconds', 0))}**" if bit else '- Uyku'
            evre = defaultdict(int)
            for e in r.get('stages') or []:
                evre[UYKU.get(str(e.get('stage')), str(e.get('stage')))] += e.get('duration_seconds', 0)
            if evre:
                satir += ' (' + ', '.join(f'{k} {sure(v)}' for k, v in sorted(evre.items(), key=lambda x: -x[1])) + ')'
            s.append(satir)
        s.append('')

    kalp = []
    hr = seri(turler['heart_rate'], 'bpm')
    if hr:
        kalp.append(f'- Nabız: ort {hr[0]:.0f}, en düşük {hr[1]:.0f}, en yüksek {hr[2]:.0f} bpm')
    if turler['resting_heart_rate']:
        kalp.append(f"- Dinlenme nabzı: {ort([r['bpm'] for r in turler['resting_heart_rate'] if 'bpm' in r]):.0f} bpm")
    hrv = seri(turler['heart_rate_variability'], 'rmssd_millis')
    if hrv:
        kalp.append(f'- HRV (RMSSD): ort {hrv[0]:.0f} ms')
    spo2 = seri(turler['oxygen_saturation'], 'percentage')
    if spo2:
        kalp.append(f'- Kan oksijeni: ort %{spo2[0]:.0f}, en düşük %{spo2[1]:.0f}')
    nefes = seri(turler['respiratory_rate'], 'rate')
    if nefes:
        kalp.append(f'- Solunum: ort {nefes[0]:.1f} /dk')
    deri = seri(turler['skin_temperature'], 'delta_celsius', 'avg_delta_celsius')
    if deri:
        kalp.append(f'- Cilt sıcaklığı sapması: ort {deri[0]:+.2f} °C')
    if turler['vo2_max']:
        kalp.append(f"- VO₂ max: {turler['vo2_max'][-1].get('ml_per_kg_per_min', 0):.1f}")
    if kalp:
        s += ['## Kalp ve vücut'] + kalp + ['']

    if turler['exercise']:
        s.append('## Antrenmanlar')
        for r in sorted(turler['exercise'], key=lambda r: r.get('start_time', '')):
            t = zaman(r.get('start_time'))
            ad = EGZERSIZ_TR.get(egzersiz_adi(r.get('type', '')), egzersiz_adi(r.get('type', '')))
            parca = [f"{t:%H:%M} {ad}", sure(r.get('duration_seconds', 0))]
            if r.get('distance_meters'):
                parca.append(f"{r['distance_meters'] / 1000:.2f} km")
            if r.get('avg_heart_rate_bpm'):
                parca.append(f"ort nabız {r['avg_heart_rate_bpm']}")
            s.append('- ' + ', '.join(parca))
        s.append('')

    olcum = []
    for tur, alan, ad, birim in (('weight', 'kilograms', 'Kilo', 'kg'), ('body_fat', 'percentage', 'Yağ oranı', '%'),
                                 ('hydration', 'liters', 'Su', 'L'), ('body_temperature', 'celsius', 'Bilek (cilt) sıcaklığı', '°C'),
                                 ('blood_pressure', 'systolic', 'Tansiyon (büyük)', 'mmHg')):
        if turler[tur]:
            deger = sum(r.get(alan, 0) for r in turler[tur]) if tur == 'hydration' else turler[tur][-1].get(alan, 0)
            olcum.append(f'- {ad}: {deger:.1f} {birim}')
    if turler['mindfulness']:
        olcum.append(f"- Nefes/farkındalık: {len(turler['mindfulness'])} oturum")
    if olcum:
        s += ['## Diğer ölçümler'] + olcum + ['']

    bilinen = {'steps', 'distance', 'active_calories', 'total_calories', 'floors_climbed', 'sleep', 'heart_rate',
               'resting_heart_rate', 'heart_rate_variability', 'oxygen_saturation', 'respiratory_rate',
               'skin_temperature', 'vo2_max', 'exercise', 'weight', 'body_fat', 'hydration', 'body_temperature',
               'blood_pressure', 'mindfulness', 'bmi', 'height', 'basal_metabolic_rate'}
    kalan = sorted(t for t in turler if t not in bilinen and not t.startswith('_') and turler[t])
    if kalan:
        s += ['## Ham kayıt sayıları'] + [f'- {t}: {len(turler[t])}' for t in kalan] + ['']

    if eklenti:
        s += eklenti.satirlar(gun)
    s.append(f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_')
    gecici = yol + '.tmp'
    with open(gecici, 'w') as f:
        f.write('\n'.join(s) + '\n')
    os.replace(gecici, yol)


if eklenti:
    eklenti.kur(TZ, DATA, db, zaman, sure, not_yaz, KEY, MAX_BODY)


class Isleyici(BaseHTTPRequestHandler):
    def _cevap(self, kod, govde):
        b = json.dumps(govde).encode()
        self.send_response(kod)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        yol, _, sorgu = self.path.partition('?')
        if yol == '/saglik/durum':
            return self._cevap(200, {'ok': True})
        if eklenti and eklenti.get(self, yol, sorgu):
            return
        if yol != '/saglik/ozet':
            return self._cevap(404, {'ok': False})
        if not hmac.compare_digest(self.headers.get('x-api-key', ''), KEY):
            return self._cevap(401, {'ok': False})
        n = 30
        for parca in sorgu.split('&'):
            if parca.startswith('gun='):
                try:
                    n = max(1, min(366, int(parca[4:])))
                except ValueError:
                    pass
        self._cevap(200, ozet(n))

    def do_POST(self):
        if eklenti and eklenti.post(self, self.path.partition('?')[0]):
            return
        if self.path not in ('/saglik', '/saglik/geri'):
            return self._cevap(404, {'ok': False})
        if not hmac.compare_digest(self.headers.get('x-api-key', ''), KEY):
            return self._cevap(401, {'ok': False})
        n = int(self.headers.get('Content-Length') or 0)
        if n <= 0 or n > MAX_BODY:
            return self._cevap(413, {'ok': False})
        govde = self.rfile.read(n)
        try:
            payload = json.loads(govde)
        except ValueError:
            return self._cevap(400, {'ok': False})
        if self.path == '/saglik/geri':
            try:
                geri_kaydet(payload['gun'], payload['kaynak'], payload['deger'])
            except (KeyError, TypeError, ValueError):
                return self._cevap(400, {'ok': False})
            return self._cevap(200, {'ok': True})
        if isinstance(payload, dict) and payload.get("test") is True:
            return self._cevap(200, {"ok": True, "test": True})
        gun = datetime.now(TZ)
        klasor = os.path.join(RAW, f'{gun:%Y-%m-%d}')
        os.makedirs(klasor, exist_ok=True)
        with gzip.open(os.path.join(klasor, f'{gun:%H%M%S-%f}.json.gz'), 'wb') as f:
            f.write(govde)
        gunler = isle(payload)
        self._cevap(200, {'ok': True, 'gunler': sorted(gunler)})

    def log_message(self, fmt, *args):
        sys.stderr.write('%s %s\n' % (time.strftime('%F %T'), fmt % args))


if __name__ == '__main__':
    if len(sys.argv) > 1 and sys.argv[1] == 'yeniden':
        c = db()
        for (gun,) in c.execute('SELECT DISTINCT gun FROM kayit ORDER BY gun').fetchall():
            not_yaz(gun)
            hafta_yaz(gun)
        durum_yaz()
        sys.exit(0)
    if len(sys.argv) > 1 and sys.argv[1] == 'kaynaklar':
        kaynaklari_yaz()
        sys.exit(0)
    if len(sys.argv) == 5 and sys.argv[1] == 'geri':   # alici.py geri 2026-01-15 huawei 62
        geri_kaydet(sys.argv[2], sys.argv[3], int(sys.argv[4]))
        sys.exit(0)
    os.makedirs(RAW, exist_ok=True)
    ThreadingHTTPServer(('127.0.0.1', PORT), Isleyici).serve_forever()
