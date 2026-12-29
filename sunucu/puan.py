"""WHOOP benzeri günlük puanlar: Toparlanma (0-100), Uyku (0-100), Yük (0-21) ve uyku borcu.

Tıbbi ölçüm değildir; kişinin kendi ortalamasına göre bir yön göstergesidir.
Yük, nabızdan değil aktif kaloriden tahmin edilir: saat nabzı saatte yaklaşık bir kez aktarıyor.
Girdi: alici.gun_ozeti() sözlükleri. 'onceki' eskiden yeniye, bugünü içermeyen günlerdir.

Zamanla iyileşme iki yoldan olur:
1. Kişisel taban: her gece ortalamayı ve olağan oynamayı günceller; az geceyle sinyalin ağırlığı düşüktür, gece biriktikçe artar.
2. Geri bildirim: kullanıcının hissi (1-5) ve Huawei puanı, ağırlıkları başlangıç değerlerinden kişiye doğru kaydırır (model()).
   Yalnız görmediği günleri eskisinden iyi tahmin ediyorsa devreye girer.
"""
import json
import math
from functools import lru_cache
from datetime import datetime

TEMEL_UYKU = 480        # dk: borç ve yük yokken gecelik ihtiyaç
DERIN_REM_HEDEF = 192   # dk: 8 saatlik uykunun %40'ı
VERIM_HEDEF = 0.95      # yatakta geçen sürenin uykuda geçen payı; altı kaliteyi düşürür
UYKU_TABANI = 180       # dk: bu sürede uyku süresi bileşeni 0 olur
BORC_GECE = 7           # borca bakılan son gece sayısı
BORC_GERI_ODEME = 60    # dk: bir gecede ihtiyaca eklenen en çok borç payı
TABAN_GUN = 4           # gece HRV / nabız / sıcaklık için gereken en az geçmiş gece
TABAN_YARI = 15         # gün: tabanda bu kadar eski bir gece yarım sayılır
AGIRLIK = {'hrv': 38, 'uyku': 28, 'dinlenme': 10, 'kalite': 9, 'yuk': 8, 'sicaklik': 7}   # öğrenmeden önceki değerler
OLAGAN = {'hrv': 0.10, 'dinlenme': 3.0, 'sicaklik': 0.25, 'yuk': 3.0}   # veri azken varsayılan gece-gece oynama (HRV logaritmik)
GERI_GUN = 8            # ağırlık öğrenmek için gereken en az geri bildirimli gün
GERI_SON = 90           # öğrenmede bakılan son geri bildirimli gün sayısı
KAYNAKLAR = {'his': (1, 5), 'huawei': (0, 100)}
YUK_KCAL = 500          # aktif kcal ölçeği: 350 kcal ~ 10,6; 700 kcal ~ 15,8


def sinirla(x, alt=0, ust=100):
    return max(alt, min(ust, x))


def ort(xs):
    return sum(xs) / len(xs) if xs else None


def yuk(o):
    k = o.get('aktif_kcal')
    return None if k is None else round(21 * (1 - math.exp(-k / YUK_KCAL)), 1)


def yuk_adi(y):
    return 'hafif' if y < 7 else 'orta' if y < 12 else 'yüksek' if y < 16 else 'çok yüksek'


def borc(geceler):
    """Son gecelerin net açığı (dk). Fazla uyku borcu azaltır ama eksiye düşürmez; verisi olmayan gece atlanır."""
    b = 0
    for o in geceler[-BORC_GECE:]:
        if o.get('uyku_dk'):
            b = max(0, b + TEMEL_UYKU - o['uyku_dk'])
    return round(b)


def ihtiyac(geceler, dunku_yuk):
    ek_yuk = sinirla(((dunku_yuk or 0) - 10) * 5, 0, 30)
    return round(TEMEL_UYKU + min(borc(geceler) / 4, BORC_GERI_ODEME) + ek_yuk)


def yatis_dk(o):
    if not o.get('uyku_bas'):
        return None
    t = datetime.fromisoformat(o['uyku_bas'])
    d = t.hour * 60 + t.minute
    return d + 1440 if d < 720 else d


def uyku_puani(o, onceki):
    if not o.get('uyku_dk'):
        return None
    gerek = ihtiyac(onceki, yuk(onceki[-1]) if onceki else None)
    b, a = {}, {}
    b['sure'], a['sure'] = sinirla((o['uyku_dk'] - UYKU_TABANI) / (gerek - UYKU_TABANI) * 100), 65
    evre = o.get('uyku_evre') or {}
    if evre.get('derin') is not None or evre.get('REM') is not None:
        # Orana değil süreye bakılır: oran, kısa uykuyu olduğundan iyi gösterir. Uyanık geçen süre puanı düşürür.
        uyanik = sum(evre.get(k, 0) for k in ('uyanık', 'yatakta uyanık', 'yatak dışı'))
        verim = o['uyku_dk'] / (o['uyku_dk'] + uyanik)
        b['kalite'] = sinirla((evre.get('derin', 0) + evre.get('REM', 0)) / DERIN_REM_HEDEF * 100) * min(1, verim / VERIM_HEDEF)
        a['kalite'] = 20
    gecmis = [y for y in map(yatis_dk, onceki[-7:]) if y is not None]
    if len(gecmis) >= 3 and yatis_dk(o) is not None:
        # İlk 30 dk sapma serbest, 3,5 saatte 0.
        b['duzen'], a['duzen'] = sinirla(100 - max(0, abs(yatis_dk(o) - ort(gecmis)) - 30) / 1.8), 15
    return {'puan': round(sum(b[k] * a[k] for k in b) / sum(a.values())), 'ihtiyac_dk': gerek,
            'bilesen': {k: round(v) for k, v in b.items()}}


def taban_z(deger, gecmis, olagan):
    """Değerin kişisel tabandan kaç olağan oynama uzakta olduğu. gecmis: [(kaç gün önce, değer)]."""
    w = [0.5 ** (g / TABAN_YARI) for g, _ in gecmis]
    m = sum(a * v for a, (_, v) in zip(w, gecmis)) / sum(w)
    # Varsayılan oynama 5 gecelik ağırlıkla karışır; gece biriktikçe kişinin kendi oynaması baskın olur.
    s2 = (5 * olagan ** 2 + sum(a * (v - m) ** 2 for a, (_, v) in zip(w, gecmis))) / (5 + sum(w))
    return (deger - m) / math.sqrt(s2)


def bilesenler(o, onceki):
    """Toparlanma bileşenleri (0-100), ağırlık çarpanları (0-1: sinyale ne kadar güvenildiği) ve taban gece sayısı."""
    b, g = {}, {}
    def gecmis(alan, f=lambda x: x):
        n = len(onceki)
        return [(n - i, f(p[alan])) for i, p in enumerate(onceki) if p.get(alan)]
    t = {'hrv': gecmis('hrv_gece', math.log), 'dinlenme': gecmis('nabiz_gece'), 'sicaklik': gecmis('sicaklik_gece')}
    bugun = {'hrv': o.get('hrv_gece') and math.log(o['hrv_gece']), 'dinlenme': o.get('nabiz_gece'), 'sicaklik': o.get('sicaklik_gece')}
    for k, v in bugun.items():
        if not v or len(t[k]) < TABAN_GUN:
            continue
        z = taban_z(v, t[k], OLAGAN[k])
        # Sıcaklıkta yalnız yükselme puan düşürür; serin gece iyi ya da kötü sayılmaz.
        b[k] = sinirla(60 + 20 * z if k == 'hrv' else 60 - 20 * z if k == 'dinlenme' else 70 - 20 * max(0, z - 0.5))
        g[k] = len(t[k]) / (len(t[k]) + 3)
    if 'dinlenme' in g:
        g['dinlenme'] *= min(1, o.get('nabiz_gece_n', 0) / 6)   # saat nabzı gecede 3-10 kez aktarıyor
    u = uyku_puani(o, onceki)
    if u:
        b['uyku'] = u['bilesen']['sure']
        if 'kalite' in u['bilesen']:
            b['kalite'] = u['bilesen']['kalite']
    dun = yuk(onceki[-1]) if onceki else None
    yukler = [(len(onceki) - i, y) for i, y in enumerate(map(yuk, onceki[:-1])) if y is not None]
    if dun is not None and len(yukler) >= TABAN_GUN:
        # Kişinin olağan gününe göre: olağan gün 60, dinlenme günü daha yüksek, ağır gün daha düşük.
        b['yuk'], g['yuk'] = sinirla(60 - 20 * taban_z(dun, yukler, OLAGAN['yuk'])), len(yukler) / (len(yukler) + 3)
    if 'uyku' not in b and 'hrv' not in b:
        return None
    return {'b': {k: round(v, 1) for k, v in b.items()}, 'g': {k: round(g.get(k, 1), 3) for k in b},
            'taban': min(len(t['hrv']), len(t['dinlenme']))}


def birlestir(x, agirlik=AGIRLIK, kayma=0):
    a = {k: agirlik[k] * x['g'][k] for k in x['b']}
    return sum(x['b'][k] * a[k] for k in a) / sum(a.values()) + kayma


def geri_puan(kaynak, deger):
    """Geri bildirimi 0-100'e çevirir: his 1-5 -> 10, 30, 50, 70, 90."""
    return deger * 20 - 10 if kaynak == 'his' else deger


def coz(A, y):
    """Küçük doğrusal sistem (Gauss, pivotlu)."""
    n = len(y)
    M = [A[i][:] + [y[i]] for i in range(n)]
    for i in range(n):
        p = max(range(i, n), key=lambda r: abs(M[r][i]))
        M[i], M[p] = M[p], M[i]
        for r in range(i + 1, n):
            f = M[r][i] / M[i][i]
            for c in range(i, n + 1):
                M[r][c] -= f * M[i][c]
    x = [0] * n
    for i in range(n - 1, -1, -1):
        x[i] = (M[i][n] - sum(M[i][c] * x[c] for c in range(i + 1, n))) / M[i][i]
    return x


ADLAR = list(AGIRLIK)
ONEM = {'his': 1.0, 'huawei': 0.5}   # his doğrudan ölçmek istediğimiz şey; Huawei ikinci görüş


def uydur(satirlar, agirlik_ogren):
    """Başlangıç ağırlıklarına bağlı (ridge) uydurma. satirlar: [(gun, kaynak, y, x)] -> (ağırlıklar, {kaynak: kayma})."""
    m = len(ADLAR)
    A = [[0.0] * (m + 2) for _ in range(m + 2)]
    v = [0.0] * (m + 2)
    for i in range(m):
        A[i][i] = 600 if agirlik_ogren else 1e9   # ağırlık değişimi ~%50 oynama payıyla başlangıca çekilir
    A[m][m] = A[m + 1][m + 1] = 1.5               # sabit kayma ~10 puan payıyla sıfıra çekilir
    for _, kaynak, y, x in satirlar:
        f = birlestir(x)
        top = sum(AGIRLIK[k] * x['g'][k] for k in x['b'])
        z = [AGIRLIK[k] * x['g'][k] / top * (x['b'][k] - f) if k in x['b'] else 0.0 for k in ADLAR]
        z += [1.0, 0.0] if kaynak == 'his' else [0.0, 1.0]
        for i in range(m + 2):
            v[i] += ONEM[kaynak] * z[i] * (y - f)
            for j in range(m + 2):
                A[i][j] += ONEM[kaynak] * z[i] * z[j]
    t = coz(A, v)
    return {k: AGIRLIK[k] * sinirla(1 + t[i], 0.3, 2.5) for i, k in enumerate(ADLAR)}, {'his': t[m], 'huawei': t[m + 1]}


@lru_cache(maxsize=512)
def _model(anahtar):
    satirlar = [(g, k, geri_puan(k, d), json.loads(x)) for g, k, d, x in anahtar]
    gunler = sorted({s[0] for s in satirlar})
    n = len(gunler)
    sonuc = {'agirlik': dict(AGIRLIK), 'kayma': 0.0, 'geri_gun': n, 'gerek_gun': GERI_GUN, 'etkin': False}
    if not n:
        return sonuc
    top = sum(ONEM[s[1]] for s in satirlar)
    def hata(tahmin):
        return math.sqrt(sum(ONEM[k] * (y - tahmin(g, k, x)) ** 2 for g, k, y, x in satirlar) / top)
    sonuc['hata_once'] = round(hata(lambda g, k, x: birlestir(x)), 1)
    if n < GERI_GUN:
        return sonuc
    # Her gün, o gün hiç görülmeden kurulan modelle tahmin edilir; ezberleyen model burada kaybeder.
    adaylar = []
    for ogren in (False, True):
        disi = {g: uydur([s for s in satirlar if s[0] != g], ogren) for g in gunler}
        adaylar.append((hata(lambda g, k, x: birlestir(x, disi[g][0], disi[g][1][k])), ogren))
    if adaylar[1][0] > 0.97 * adaylar[0][0]:
        adaylar.pop()   # ağırlık değiştirmek, yalnız kaydırmaya göre belirgin kazandırmıyor
    en_iyi, ogren = min(adaylar)
    if en_iyi > 0.93 * hata(lambda g, k, x: birlestir(x)):
        return sonuc
    w, kay = uydur(satirlar, ogren)
    say = {k: sum(ONEM[k] for s in satirlar if s[1] == k) for k in ONEM}
    sonuc.update(agirlik=w, kayma=sinirla(sum(kay[k] * say[k] for k in say) / top, -15, 15), etkin=True, hata_sonra=round(en_iyi, 1))
    return sonuc


def model(etiketler, gun):
    """Yalnız 'gun'den önceki geri bildirimlerle öğrenir: geçmiş puanlar sonradan değişmez, gün kendi cevabını görmez."""
    e = [x for x in etiketler if x[0] < gun]
    son = sorted({x[0] for x in e})[-GERI_SON:]
    return _model(tuple(x for x in e if x[0] in set(son)))


def hazirlik(o, onceki, m=None):
    """Toparlanma. Anahtar adları Mac uygulamaları için korunur; 'dinlenme' artık uykudaki nabızdır."""
    x = bilesenler(o, onceki)
    if not x:
        return None
    m = m or _model(())
    puan = round(sinirla(birlestir(x, m['agirlik'], m['kayma'])))
    durum = 'Hazırsın' if puan >= 80 else 'İyi' if puan >= 65 else 'Orta' if puan >= 45 else 'Dinlenme günü'
    return {'puan': puan, 'durum': durum, 'bilesen': {k: round(v) for k, v in x['b'].items()}, 'kalibre_gun': x['taban'],
            'ogrenme': {k: m[k] for k in ('geri_gun', 'gerek_gun', 'etkin', 'hata_once', 'hata_sonra') if k in m}}


def puanla(o, onceki, m=None):
    """Özet sözlüğüne 'hazirlik' ve 'skor' ekler."""
    h, u, y = hazirlik(o, onceki, m), uyku_puani(o, onceki), yuk(o)
    if h:
        o['hazirlik'] = h
    if u or y is not None:
        o['skor'] = {'uyku': u and u['puan'], 'uyku_bilesen': u and u['bilesen'], 'ihtiyac_dk': u and u['ihtiyac_dk'],
                     'yuk': y, 'borc_dk': borc(onceki + [o])}
    return o
