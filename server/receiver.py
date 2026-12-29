#!/usr/bin/env python3
"""Receives HC Webhook data, stores it in SQLite, scores each day and writes Markdown health notes."""
import functools, gzip, hmac, json, os, re, shutil, sqlite3, sys, tempfile, threading, time, urllib.request
from collections import defaultdict
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from zoneinfo import ZoneInfo

# The service runs with 'python3 -I', which does not add the script's folder to the path.
sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import score
try:
    # Optional: setup(), note_lines(day), get(handler, path, query), post(handler, path); skipped if absent.
    # get() and post() run before the key is checked, so a plugin must check access to its own paths.
    import plugin
except ModuleNotFoundError as e:
    if e.name != 'plugin':
        raise
    plugin = None

DATA = os.environ.get('HEALTH_DATA') or os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(DATA, 'veri.db')
RAW = os.path.join(DATA, 'raw')
AYAR = {'language': 'en', 'timezone': 'Europe/Istanbul', 'vault': os.path.join(DATA, 'vault'), 'notes_path': 'notes/health',
        'wake_time': '07:00', 'age': 30, 'source_note': None, 'sources': ['nl.appyhapps.healthsync'], 'path': '/health', 'raw_days': 30}
if os.path.exists(os.path.join(DATA, 'config.json')):
    with open(os.path.join(DATA, 'config.json')) as f:
        AYAR.update(json.load(f))
EN = AYAR['language'] != 'tr'
TZ = ZoneInfo(AYAR['timezone'])
NOT_YOLU = AYAR['notes_path'].strip('/')    # path inside the vault; also used in links between notes
NOTES = os.path.join(os.path.expanduser(AYAR['vault']), NOT_YOLU)
KALKIS = AYAR['wake_time']
KOK = '/' + AYAR['path'].strip('/')         # URL prefix
KEY = open(os.path.join(DATA, 'key')).read().strip()
PORT = int(os.environ.get('HEALTH_PORT', '8787'))
MAX_BODY = 5 * 1024 * 1024
EN_COK_ISTEK = 32                           # requests handled at once; more are refused, so memory stays bounded
EN_COK_GUN = 60                             # days one payload may touch
KILIT = threading.RLock()                   # one writer or summary at a time


def kilitli(f):
    @functools.wraps(f)
    def g(*a, **k):
        with KILIT:
            return f(*a, **k)
    return g


def yaz(yol, metin):
    """Replaces a note in one step; the temporary name is unique, so two writers cannot collide."""
    os.makedirs(os.path.dirname(yol), exist_ok=True)
    fd, gecici = tempfile.mkstemp(dir=os.path.dirname(yol), prefix='.', suffix='.tmp')
    try:
        with os.fdopen(fd, 'w') as f:
            f.write(metin)
        os.replace(gecici, yol)
    except BaseException:
        os.unlink(gecici)
        raise


# Health Connect sleep stage codes (SleepSessionRecord.STAGE_TYPE_*) and the internal names used in the data and the API
UYKU = {'0': 'bilinmiyor', '1': 'uyanık', '2': 'uyku', '3': 'yatak dışı', '4': 'hafif', '5': 'derin', '6': 'REM', '7': 'yatakta uyanık',
'STAGE_TYPE_DEEP': 'derin', 'STAGE_TYPE_LIGHT': 'hafif', 'STAGE_TYPE_REM': 'REM',
        'STAGE_TYPE_AWAKE': 'uyanık', 'STAGE_TYPE_SLEEPING': 'uyku', 'STAGE_TYPE_OUT_OF_BED': 'yatak dışı',
        'STAGE_TYPE_AWAKE_IN_BED': 'yatakta uyanık', 'STAGE_TYPE_UNKNOWN': 'bilinmiyor'}


def T(tr, en):
    return en if EN else tr


def vir(x):
    """Decimal separator for the note language."""
    return x if EN else x.replace('.', ',')


def bin_(x):
    """Thousands separator for the note language."""
    return x if EN else x.replace(',', '.')


KELIME = {'hafif': 'light', 'orta': 'moderate', 'yüksek': 'high', 'çok yüksek': 'very high',
          'Hazırsın': 'Ready', 'İyi': 'Good', 'Orta': 'Fair', 'Dinlenme günü': 'Rest day'}
EVRE_EN = {'derin': 'deep', 'uyanık': 'awake', 'uyku': 'asleep', 'yatak dışı': 'out of bed', 'yatakta uyanık': 'awake in bed',
           'bilinmiyor': 'unknown', 'hafif': 'light'}


def sozcuk(x):
    return KELIME.get(x, x) if EN else x


def evre_adi(x):
    return EVRE_EN.get(x, x) if EN else x


# Only the source apps in config.json are accepted (default: Health Sync), so steps written by two apps are not counted twice.
# Rejected ones are counted: 'receiver.py sources' helps find the package name when connecting another watch.
# Totals without a source cannot be filtered; revoke the phone's own health app's Health Connect write permission for those.
IZINLI_KAYNAK = set(AYAR['sources'])


def db():
    c = sqlite3.connect(DB, timeout=15)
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


# Everything in a payload ends up in the database, and some of it in notes that people and AI assistants read.
# So a record keeps only the fields below: numbers inside a plausible range, valid times and known words. Anything else is dropped.
NABIZ, ORAN = (20, 260), (0, 100)
SAYI = {'count': (0, 200000), 'meters': (0, 1e6), 'calories': (0, 20000), 'floors': (0, 5000), 'duration_seconds': (0, 172800),
        'bpm': NABIZ, 'avg_heart_rate_bpm': NABIZ, 'max_heart_rate_bpm': NABIZ, 'percentage': ORAN, 'rmssd_millis': (0.1, 1000),
        'celsius': (0, 60), 'delta_celsius': (-20, 20), 'avg_delta_celsius': (-20, 20), 'rate': (1, 100), 'kilograms': (1, 700),
        'liters': (0, 50), 'systolic': (20, 350), 'diastolic': (10, 250), 'ml_per_kg_per_min': (1, 120), 'value': (0, 1000),
        'distance_meters': (0, 1e6), 'steps': (0, 200000)}
TOPLU = {'heart_rate': NABIZ, 'heart_rate_variability': (0.1, 1000), 'oxygen_saturation': ORAN, 'respiratory_rate': (1, 100),
         'skin_temperature': (-20, 20)}     # range of avg, min and max in aggregated records
ZAMAN = ('time', 'start_time', 'end_time', 'session_end_time')
# Accepted record types and the field each needs (one of them, if several). Other types are not used, so they are not stored.
GEREKLI = {'steps': ['count'], 'distance': ['meters'], 'active_calories': ['calories'], 'total_calories': ['calories'],
           'floors_climbed': ['floors'], 'sleep': ['duration_seconds'], 'heart_rate': ['bpm', 'avg'], 'resting_heart_rate': ['bpm'],
           'heart_rate_variability': ['rmssd_millis', 'avg'], 'oxygen_saturation': ['percentage', 'avg'], 'respiratory_rate': ['rate', 'avg'],
           'skin_temperature': ['delta_celsius', 'avg_delta_celsius'], 'body_temperature': ['celsius'], 'vo2_max': ['ml_per_kg_per_min'],
           'exercise': ['duration_seconds'], 'weight': ['kilograms'], 'height': ['meters'], 'bmi': ['value'], 'body_fat': ['percentage'],
           'hydration': ['liters'], 'blood_pressure': ['systolic'], 'mindfulness': ZAMAN}
KAYNAK = re.compile(r'[A-Za-z0-9._-]{1,120}')


def gecerli_zaman(x):
    if not isinstance(x, str) or len(x) > 40:
        return False
    try:
        t = zaman(x)
        return t is not None and 2010 <= t.year and t <= datetime.now(TZ) + timedelta(hours=1)
    except (ValueError, OverflowError):
        return False


def temizle(tur, r):
    """The safe part of a record, or None if a known field is wrong."""
    if not isinstance(r, dict):
        return None
    o = {}
    for k, v in r.items():
        sinir = TOPLU.get(tur) if k in ('avg', 'min', 'max') else SAYI.get(k)
        if v is None:
            continue
        if k in ZAMAN:
            if not gecerli_zaman(v):
                return None
            o[k] = v
        elif sinir:
            if isinstance(v, bool) or not isinstance(v, (int, float)) or not sinir[0] <= v <= sinir[1]:
                return None
            o[k] = v
    if tur in GEREKLI and not any(k in o for k in GEREKLI[tur]):
        return None
    if tur == 'exercise':
        if 'start_time' not in o:
            return None
        ad = str(r.get('type')).replace('EXERCISE_TYPE_', '')
        o['type'] = ad if ad in EGZERSIZ or ad.replace('_', ' ').lower() in EGZERSIZ.values() else '0'
    if tur == 'sleep':
        evreler = r.get('stages') or []
        if not isinstance(evreler, list) or 'session_end_time' not in o:
            return None
        o['stages'] = []
        for e in evreler:
            t = temizle('stage', e)
            if t is None:
                return None
            o['stages'].append(dict(t, stage=str(e.get('stage')) if str(e.get('stage')) in UYKU else '0'))
    m = r.get('metadata')
    if isinstance(m, dict):
        o['metadata'] = {k: m[k] for k in ('id', 'data_origin') if isinstance(m.get(k), str) and len(m[k]) <= 200}
    return o


def oku_json(govde):
    """JSON object, or ValueError. NaN and Infinity are not JSON and would break every later calculation."""
    def yok(x):
        raise ValueError(x)
    try:
        p = json.loads(govde, parse_constant=yok)
    except RecursionError:
        raise ValueError('too deep') from None
    if not isinstance(p, dict):
        raise ValueError('not an object')
    return p


@kilitli
def isle(payload):
    """Stores a payload. Returns the days it changed and how many records were dropped."""
    gunler, kayitlar, atilan = set(), [], 0
    c = db()
    with c:
        for tur, liste in payload.items():
            if tur in ('timestamp', 'app_version', 'timezone') or not isinstance(liste, list):
                continue
            if tur == 'deleted':
                for d in liste:
                    kid = d.get('id') if isinstance(d, dict) else None
                    if isinstance(kid, str):
                        gunler.update(g for (g,) in c.execute('SELECT gun FROM kayit WHERE kid = ?', (kid,)))
                        c.execute('DELETE FROM kayit WHERE kid = ?', (kid,))
                continue
            if tur not in GEREKLI:
                atilan += len(liste)
                continue
            for ham in liste:
                m = ham.get('metadata') if isinstance(ham, dict) else None
                kaynak = m.get('data_origin') if isinstance(m, dict) else None
                if kaynak and (not isinstance(kaynak, str) or kaynak not in IZINLI_KAYNAK):
                    kaynak = kaynak if isinstance(kaynak, str) and KAYNAK.fullmatch(kaynak) else '(invalid name)'
                    c.execute('INSERT INTO elenen VALUES (?, ?, 1, ?) ON CONFLICT (kaynak, tur) DO UPDATE SET sayi = sayi + 1, son = excluded.son',
                              (kaynak, tur, datetime.now(TZ).isoformat(timespec='minutes')))
                    continue
                r = temizle(tur, ham)
                t = kayit_zamani(tur, r) if r else None
                if t is None:
                    atilan += 1
                    continue
                kayitlar.append((t.date().isoformat(), tur, r))
        son_gunler = set(sorted({k[0] for k in kayitlar})[-EN_COK_GUN:])
        for gun, tur, r in kayitlar:
            if gun not in son_gunler:
                atilan += 1
                continue
            anahtar, kid = kayit_anahtari(tur, r)
            c.execute('INSERT OR REPLACE INTO kayit VALUES (?, ?, ?, ?, ?)', (anahtar, tur, gun, kid, json.dumps(r, ensure_ascii=False)))
            gunler.add(gun)
    c.close()
    guncelle(sorted(gunler)[-EN_COK_GUN:])
    return gunler, atilan


def guncelle(gunler):
    """Rewrites the notes of the given days. One failing note must not block the others or the phone's next sync."""
    isler = [(not_yaz, g) for g in gunler]
    isler += [(hafta_yaz, g) for g in {hafta_gunleri(g)[0]: g for g in gunler}.values()]
    isler += [(durum_yaz,)] if gunler else []
    for f, *a in isler:
        try:
            f(*a)
        except Exception as e:
            print('note failed:', f.__name__, *a, type(e).__name__, file=sys.stderr)


def sure(sn):
    sn = int(round(sn))
    s, d = divmod(sn // 60, 60)
    if s:
        return T(f'{s} sa {d} dk', f'{s} h {d} min')
    return T(f'{d} dk', f'{d} min')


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


# Health Connect exercise type codes (ExerciseSessionRecord.EXERCISE_TYPE_*)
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
    t = EGZERSIZ.get(t, t.replace('_', ' ').lower())
    return t if t in EGZERSIZ.values() else 'other workout'


def gun_turleri(c, gun):
    turler = defaultdict(list)
    for tur, veri in c.execute('SELECT tur, veri FROM kayit WHERE gun = ?', (gun,)):
        turler[tur].append(json.loads(veri))
    # If the watch sent raw records for the day, ignore daily totals without a source so nothing is counted twice.
    for tur, liste in turler.items():
        if any((r.get('metadata') or {}).get('data_origin') for r in liste):
            turler[tur] = [r for r in liste if (r.get('metadata') or {}).get('data_origin')]
        elif tur in ('steps', 'distance', 'active_calories', 'total_calories') and len(liste) > 1:
            # Totals without a source are overlapping windows: take the largest (widest) one.
            turler[tur] = [max(liste, key=lambda r: r.get('count') or r.get('meters') or r.get('calories') or 0)]
    if turler.get('sleep'):
        # Samples of a sleep that began before midnight are stored under the previous day.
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
    """Samples taken during sleep only, so daytime samples do not move the score."""
    araliklar, olcum = uyku_araliklari(turler), {}
    for r in turler[tur] + turler.get('_dun_' + tur, []):
        t, v = zaman(r.get('time')), r.get(GECE_TURLERI[tur])
        if t and v and any(a <= t <= b for a, b in araliklar):
            olcum[t] = v
    return list(olcum.values())


def ana_uyku(turler):
    """The main sleep of the night: pieces less than 90 minutes apart count as one; the longest is chosen."""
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
        o['adim'] = round(sum(r.get('count', 0) for r in turler['steps']))    # the app expects whole numbers
        saatlik = [0] * 24
        var = False
        for r in turler['steps']:
            t, b = zaman(r.get('start_time')), zaman(r.get('end_time'))
            if t and b and (b - t) <= timedelta(hours=2):
                saatlik[t.hour] += r.get('count', 0)
                var = True
        if var:
            o['adim_saatlik'] = [round(x) for x in saatlik]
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
            # The session length includes minutes awake in bed; they are subtracted from sleep time.
            o['uyku_dk'] = max(0, o['uyku_dk'] - sum(evre.get(k, 0) for k in ('uyanık', 'yatakta uyanık', 'yatak dışı')))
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
                           'nabiz': round(r['avg_heart_rate_bpm']) if r.get('avg_heart_rate_bpm') else None} for r in sorted(turler['exercise'], key=lambda r: r.get('start_time', ''))]
    if turler['floors_climbed']:
        o['kat'] = round(sum(r.get('floors', 0) for r in turler['floors_climbed']))
    if turler['weight']:
        o['kilo'] = turler['weight'][-1].get('kilograms')
    # Active minutes: awake minutes with heart rate above 40% of the range between resting and maximum
    # (Fitbit's 'fat burn' threshold, Karvonen method); the logged workout time is used if it is longer.
    maks = 208 - 0.7 * AYAR['age']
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
    """Which app sends which data types: accepted and rejected."""
    c = db()
    alinan = defaultdict(set)
    for tur, veri in c.execute('SELECT tur, veri FROM kayit'):
        k = (json.loads(veri).get('metadata') or {}).get('data_origin')
        alinan[k or '(no source)'].add(tur)
    print('Accepted:')
    for k in sorted(alinan):
        print(f"  {k}: {', '.join(sorted(alinan[k]))}")
    print("Rejected (to accept one, add it to 'sources' in config.json):")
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
    """Feedback with that day's score components: [(day, source, value, components_json)]."""
    return [tuple(r) for r in c.execute(
        'SELECT g.gun, g.kaynak, g.deger, p.bilesen FROM geri g JOIN puan_gun p ON p.gun = g.gun ORDER BY g.gun, g.kaynak')]


def puanla(c, o, onceki, et=None):
    score.puanla(o, onceki, score.model(etiketler(c) if et is None else et, o['gun']))
    g = dict(c.execute('SELECT kaynak, deger FROM geri WHERE gun = ?', (o['gun'],)))
    if g:
        o['geri'] = g
    return o


@kilitli
def geri_kaydet(gun, kaynak, deger):
    """How the user feels (1-5) or the Huawei score (0-100). Bad input raises ValueError."""
    kaynak = 'his' if kaynak == 'feeling' else kaynak
    if kaynak not in score.KAYNAKLAR or isinstance(deger, bool) or not isinstance(deger, int):
        raise ValueError('source or value')
    if not isinstance(gun, str):
        raise ValueError('day')
    gun = datetime.strptime(gun, '%Y-%m-%d').date().isoformat()   # '2026-1-5' becomes '2026-01-05'
    alt, ust = score.KAYNAKLAR[kaynak]
    if not alt <= deger <= ust or not '2010-01-01' <= gun <= datetime.now(TZ).date().isoformat():
        raise ValueError('out of range')
    c = db()
    with c:
        c.execute('INSERT OR REPLACE INTO geri VALUES (?, ?, ?, ?)', (gun, kaynak, deger, datetime.now(TZ).isoformat()))
    c.close()
    not_yaz(gun)
    durum_yaz()


@kilitli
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


GUN_ADI = T(['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'], ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'])


def hafta_gunleri(gun):
    d = datetime.fromisoformat(gun).date()
    pzt = d - timedelta(days=d.weekday())
    return [(pzt + timedelta(days=i)).isoformat() for i in range(7)]


def bicim_sayi(n):
    return bin_(f'{int(n):,}')


def puan_hucreleri(o):
    h, k = o.get('hazirlik'), o.get('skor') or {}
    y = k.get('yuk')
    return ' | '.join([str(h['puan']) if h else '–', str(k['uyku']) if k.get('uyku') is not None else '–',
                       vir(str(y)) if y is not None else '–'])


DURUM_BASLIK = T("""---
{
  "kind": "fact",
  "title": "Sağlık durumu (güncel puanlar)",
  "project": "saglik-verisi",
  "status": "active",
  "visibility": "internal",
  "aliases": ["bugün nasılım", "toparlanma", "hazırlık puanı", "uyku borcu", "uykum nasıl", "yorgunum", "bugün spora gideyim mi", "antrenman yapayım mı", "kaçta yatayım", "sağlık puanım"]
}
---
""", """---
{
  "kind": "fact",
  "title": "Health status (current scores)",
  "project": "health",
  "status": "active",
  "visibility": "internal",
  "aliases": ["how am I doing today", "recovery", "readiness score", "sleep debt", "how is my sleep", "I'm tired", "should I go to the gym today", "should I work out", "when should I go to bed", "my health score"]
}
---
""")


def ogrenme_yazisi(m):
    if m['etkin']:
        return T(f"{m['geri_gun']} günlük geri bildirimle ağırlıklar sana göre ayarlı; görmediği günlerde ortalama sapma {vir(m['hata_once'])} puandan {vir(m['hata_sonra'])} puana indi.",
                 f"With {m['geri_gun']} days of feedback, the weights are tuned to you; on unseen days the average error dropped from {vir(m['hata_once'])} to {vir(m['hata_sonra'])} points.")
    if m['geri_gun'] < m['gerek_gun']:
        return T(f"{m['geri_gun']}/{m['gerek_gun']} günlük geri bildirim var; o sayıya kadar başlangıç ağırlıkları geçerli. Kaynak: Mac kartındaki \"Bugün nasılsın?\" (1–5) ya da Huawei puanı.",
                 f"{m['geri_gun']}/{m['gerek_gun']} days of feedback collected; initial weights apply until then. Source: Mac card \"How are you feeling today?\" (1–5) or Huawei score.")
    return T(f"{m['geri_gun']} günlük geri bildirim var ama ağırlık değiştirmek henüz daha iyi tahmin vermiyor; başlangıç ağırlıkları geçerli.",
             f"{m['geri_gun']} days of feedback collected, but adjusting the weights does not yet give better predictions; initial weights apply.")


@kilitli
def durum_yaz():
    """Single page read by the second brain when talking about the day: latest scores, debt, tonight's target, 7-day trend."""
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
    s = [T(f'# Sağlık durumu · {son["gun"]}', f'# Health status · {son["gun"]}'), '',
         T('> Sunucu her yeni saat verisinde yeniden yazar; elle düzenleme. Tıbbi ölçüm değil, kendi ortalamana göre yön göstergesi.',
           '> The server rewrites this on every new watch sync; do not edit manually. Not a medical measurement, just a directional guide against your own average.'), '']
    if son is not bugun:
        s += [T(f'- **Dikkat:** bugünün ({bugun["gun"]}) uyku verisi henüz yok; aşağıdaki toparlanma ve uyku {son["gun"]} gününe ait.',
                f"- **Note:** today's ({bugun['gun']}) sleep data is not in yet; recovery and sleep below are from {son['gun']}."), '']
    s += [T('## Puanlar', '## Scores'), T(f'- Toparlanma: **{h["puan"]} / 100 · {h["durum"]}**', f'- Recovery: **{h["puan"]} / 100 · {sozcuk(h["durum"])}**')]
    if k.get('uyku') is not None:
        s.append(T(f'- Uyku: **{k["uyku"]} / 100** ({sure(son["uyku_dk"] * 60)} uyku, ihtiyaç {sure(k["ihtiyac_dk"] * 60)})',
                   f'- Sleep: **{k["uyku"]} / 100** ({sure(son["uyku_dk"] * 60)} sleep, need {sure(k["ihtiyac_dk"] * 60)})'))
    y = (bugun.get('skor') or {}).get('yuk')
    if y is not None:
        s.append(vir(T(f'- Bugünkü yük: **{y} / 21** ({score.yuk_adi(y)}; kaloriden tahmin, saatte başlatılmayan ağırlık antrenmanını eksik gösterir)',
                       f"- Today's strain: **{y} / 21** ({sozcuk(score.yuk_adi(y))}; estimated from calories, undercounts strength workouts not started on the watch)")))
    b = h['bilesen']
    ad = {'hrv': T('gece HRV', 'night HRV'), 'dinlenme': T('gece nabzı', 'night heart rate'), 'sicaklik': T('gece sıcaklığı', 'night temperature'), 'uyku': T('uyku süresi', 'sleep duration'), 'kalite': T('uyku kalitesi', 'sleep quality'), 'yuk': T('önceki günün yükü', "previous day's strain")}
    dusuk = [ad[x] for x in sorted(b, key=b.get) if b[x] < 50]
    s.append(T('- Puanı aşağı çeken: ', '- Dragging the score down: ') + (', '.join(dusuk) if dusuk else T('belirgin bir şey yok', 'nothing notable')))

    if b.get('sicaklik', 100) < 40 and b.get('dinlenme', 100) < 40:
        s.append(T('- Gece sıcaklığın ve gece nabzın birlikte kendi ortalamanın belirgin üstünde; bugün yüklenme, nasıl hissettiğine bak.',
                   '- Both your night temperature and night heart rate are clearly above your average; take it easy today and check how you feel.'))
    s.append(T('- Öğrenme: ', '- Learning: ') + ogrenme_yazisi(h['ogrenme']))

    p = h['puan']
    hedef = T('yüksek yük kaldırır (12–16)', 'can handle high strain (12–16)') if p >= 80 else T('orta yük (8–12)', 'moderate strain (8–12)') if p >= 65 else T('hafif–orta yük (5–9); ağırlıkta rekor deneme', 'light–moderate strain (5–9); skip lifting PRs') if p >= 45 else T('hafif gün (5 altı); yürüyüş yeter', 'light day (under 5); a walk is enough')
    s += ['', T('## Ne yapmalı', '## What to do'), T(f'- Önerilen yük: {hedef}.', f'- Suggested strain: {hedef}.')]
    gerek = score.ihtiyac(gunler, y)
    kalk = int(KALKIS[:2]) * 60 + int(KALKIS[3:])
    def saat(dk):
        return f'{dk % 1440 // 60:02d}:{dk % 60:02d}'
    s.append(T(f'- Uyku borcu (son {score.BORC_GECE} gece): **{sure(score.borc(gunler) * 60)}**. Sıradaki gece ihtiyaç {sure(gerek * 60)}: {KALKIS} kalkış için {saat(kalk - gerek)}\'te uyumuş olmak gerekir; 7,5 saat için en geç {saat(kalk - 450)}.',
               f'- Sleep debt (last {score.BORC_GECE} nights): **{sure(score.borc(gunler) * 60)}**. Next night need {sure(gerek * 60)}: for a {KALKIS} wake-up, be asleep by {saat(kalk - gerek)}; for 7.5 hours, by {saat(kalk - 450)} at the latest.'))

    s += ['', T('## Son 7 gün', '## Last 7 days'), '', T('| Gün | Toparlanma | Uyku puanı | Yük | Uyku | Yatış | Gece HRV |', '| Day | Recovery | Sleep score | Strain | Sleep | Bedtime | Night HRV |'), '|---|---|---|---|---|---|---|']
    for o in gunler[-7:]:
        yatis = o['uyku_bas'][11:16] if o.get('uyku_bas') else '–'
        s.append(f'| [[{NOT_YOLU}/{o["gun"]}\\|{o["gun"][5:]}]] | {puan_hucreleri(o)} | {sure(o["uyku_dk"] * 60) if o.get("uyku_dk") else "–"} | {yatis} | {str(round(o["hrv_gece"])) + " ms" if o.get("hrv_gece") else "–"} |')
    s += ['', T(f'Hesap ve sınırlar: [[{AYAR["source_note"]}]]', f'Method and limits: [[{AYAR["source_note"]}]]')] if AYAR['source_note'] else []
    s += ['', T(f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_', f'_Last updated: {datetime.now(TZ):%Y-%m-%d %H:%M}_')]
    yol = os.path.join(NOTES, 'durum.md')
    yaz(yol, DURUM_BASLIK + '\n'.join(s) + '\n')


@kilitli
def hafta_yaz(gun):
    bugun = datetime.now(TZ).date().isoformat()
    gunler = [g for g in hafta_gunleri(gun) if g <= bugun]
    if not gunler:
        return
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

    s = [T(f'# Sağlık haftası · {yil}-W{hf:02d} ({gunler[0]} – {hafta_gunleri(gun)[-1]})',
           f'# Health week · {yil}-W{hf:02d} ({gunler[0]} – {hafta_gunleri(gun)[-1]})'), '',
         T('> Sunucu her yeni veride otomatik yeniden yazar; elle düzenleme. Günlük ayrıntılar aşağıdaki gün notlarında.',
           '> The server rewrites this automatically on every new sync; do not edit manually. Daily details are in the daily notes below.'), '']

    s.append(T('## Özet', '## Summary'))
    if not tam:
        s.append(T('- Hafta bugün başladı; adım karşılaştırmaları gün bitince görünecek. Geçen haftanın tam raporu bir önceki hafta notunda.',
                   "- The week started today; step comparisons will appear after the day ends. Last week's full report is in the previous week's note."))
    if adim:
        satir = T(f'- Adım: toplam **{bicim_sayi(sum(adim))}**, günlük ortalama **{bicim_sayi(sum(adim) / len(adim))}**',
                  f'- Steps: total **{bicim_sayi(sum(adim))}**, daily average **{bicim_sayi(sum(adim) / len(adim))}**')
        if adim_g:
            fark = (sum(adim) / len(adim) - sum(adim_g) / len(adim_g)) / max(sum(adim_g) / len(adim_g), 1) * 100
            satir += T(f' (geçen haftaya göre {fark:+.0f}%)', f' ({fark:+.0f}% vs last week)')
        s.append(satir)
        s.append(T(f'- 10.000 adımı geçen gün: {sum(1 for a in adim if a >= 10000)} / {len(adim)} tamamlanan gün',
                   f'- Days over 10,000 steps: {sum(1 for a in adim if a >= 10000)} / {len(adim)} completed days'))
    if uyku:
        satir = T(f'- Uyku: gecelik ortalama **{sure(sum(uyku) / len(uyku) * 60)}**, en kısa {sure(min(uyku) * 60)}, en uzun {sure(max(uyku) * 60)}',
                  f'- Sleep: nightly average **{sure(sum(uyku) / len(uyku) * 60)}**, shortest {sure(min(uyku) * 60)}, longest {sure(max(uyku) * 60)}')
        if uyku_g:
            satir += T(f' (geçen hafta ort. {sure(sum(uyku_g) / len(uyku_g) * 60)})',
                       f' (last week avg. {sure(sum(uyku_g) / len(uyku_g) * 60)})')
        s.append(satir)
        borc = sum(max(480 - u, 0) for u in uyku)
        if borc:
            s.append(T(f'- 8 saat hedefe göre haftalık uyku açığı: {sure(borc * 60)}',
                       f'- Weekly sleep shortfall vs 8-hour target: {sure(borc * 60)}'))
    if dinl:
        satir = T(f'- Dinlenme nabzı: ortalama **{sum(dinl) / len(dinl):.0f} bpm**',
                  f'- Resting heart rate: average **{sum(dinl) / len(dinl):.0f} bpm**')
        if dinl_g:
            satir += T(f' (geçen hafta {sum(dinl_g) / len(dinl_g):.0f})',
                       f' (last week {sum(dinl_g) / len(dinl_g):.0f})')
        s.append(satir)
    if hrv:
        s.append(T(f'- HRV: ortalama {sum(hrv) / len(hrv):.0f} ms',
                   f'- HRV: average {sum(hrv) / len(hrv):.0f} ms'))
    top = [o['hazirlik']['puan'] for o in bu if o.get('hazirlik')]
    if top:
        s.append(T(f'- Toparlanma: ortalama **{sum(top) / len(top):.0f} / 100**, en düşük {min(top)}, en yüksek {max(top)}',
                   f'- Recovery: average **{sum(top) / len(top):.0f} / 100**, lowest {min(top)}, highest {max(top)}'))
    if spo2:
        s.append(T(f'- Kan oksijeni: ortalama %{sum(spo2) / len(spo2):.0f}',
                   f'- Blood oxygen: average {sum(spo2) / len(spo2):.0f}%'))
    saat_var = any(o.get('uyku_dk') or o.get('nabiz_ort') for o in bu + gecen)
    if saat_var:
        s.append(T(f'- Antrenman: {len(ant)} seans, toplam {ant_dk} dk (DSÖ önerisi haftada 150 dk)',
                   f'- Workouts: {len(ant)} sessions, total {ant_dk} min (WHO recommends 150 min/week)'))
    else:
        s.append(T('- Uyku, nabız ve antrenman saat bağlanınca eklenecek; şimdilik yalnız telefon adımları var.',
                   '- Sleep, heart rate, and workouts will appear once a watch is connected; only phone steps are available for now.'))
    s.append('')

    gozlem = []
    if len(adim) >= 2:
        en = max((o for o in tam if o.get('adim') is not None), key=lambda o: o['adim'])
        dus = min((o for o in tam if o.get('adim') is not None), key=lambda o: o['adim'])
        gozlem.append(T(f'En hareketli gün {GUN_ADI[datetime.fromisoformat(en["gun"]).weekday()]} ({bicim_sayi(en["adim"])} adım), en durgun gün {GUN_ADI[datetime.fromisoformat(dus["gun"]).weekday()]} ({bicim_sayi(dus["adim"])}).',
                        f'Most active day was {GUN_ADI[datetime.fromisoformat(en["gun"]).weekday()]} ({bicim_sayi(en["adim"])} steps), least active was {GUN_ADI[datetime.fromisoformat(dus["gun"]).weekday()]} ({bicim_sayi(dus["adim"])}).'))
    if uyku and len(uyku) >= 3:
        if sum(uyku) / len(uyku) < 420:
            gozlem.append(T('Ortalama uyku 7 saatin altında; önümüzdeki hafta yatışı 30–45 dakika öne çekmek dikkat ve hafıza için en büyük kazanç olur.',
                            'Average sleep is under 7 hours; moving bedtime 30–45 minutes earlier next week is the biggest win for focus and memory.'))
        bas = []
        for o in bu:
            if o.get('uyku_bas'):
                t = datetime.fromisoformat(o['uyku_bas'])
                h = t.hour + t.minute / 60
                bas.append(h + 24 if h < 12 else h)
        if len(bas) >= 3 and max(bas) - min(bas) >= 2:
            gozlem.append(T(f'Yatış saati hafta içinde {sure((max(bas) - min(bas)) * 3600)} oynadı; sabit saat uykuya dalmayı hızlandırır.',
                            f'Bedtime shifted by {sure((max(bas) - min(bas)) * 3600)} during the week; a consistent bedtime helps you fall asleep faster.'))
    if dinl and dinl_g and sum(dinl) / len(dinl) - sum(dinl_g) / len(dinl_g) >= 3:
        gozlem.append(T('Dinlenme nabzı geçen haftaya göre yükseldi: yorgunluk, stres ya da az uyku işareti olabilir; bu hafta 1–2 hafif gün ekle.',
                        'Resting heart rate rose vs last week: this may signal fatigue, stress, or short sleep; add 1–2 light days this week.'))
    elif dinl and dinl_g and sum(dinl) / len(dinl) - sum(dinl_g) / len(dinl_g) <= -3:
        gozlem.append(T('Dinlenme nabzı geçen haftaya göre düştü: kondisyon için iyi işaret.',
                        'Resting heart rate dropped vs last week: a good sign for fitness.'))
    if not tam or not saat_var:
        pass
    elif ant_dk < 150:
        gozlem.append(T(f'Haftalık hareket önerisine {150 - ant_dk} dk eksik; 30 dakikalık tempolu yürüyüşler de sayılır.',
                        f'{150 - ant_dk} min short of the weekly activity guideline; 30-minute brisk walks count too.'))
    else:
        gozlem.append(T('Haftalık 150 dakika hareket hedefi tamam.',
                        'Weekly 150-minute activity goal reached.'))
    if gozlem:
        s += [T('## Gözlemler', '## Observations')] + [f'- {g}' for g in gozlem] + ['']

    s += [T('## Günler', '## Days'), '', T('| Gün | Toparlanma | Uyku puanı | Yük | Adım | Uyku | Dinlenme | Antrenman |', '| Day | Recovery | Sleep score | Strain | Steps | Sleep | Resting HR | Workout |'), '|---|---|---|---|---|---|---|---|']
    for o in bu:
        ad = GUN_ADI[datetime.fromisoformat(o['gun']).weekday()]
        dk = sum(a.get('dk') or 0 for a in (o.get('antrenman') or []))
        s.append(f'| [[{NOT_YOLU}/{o["gun"]}\\|{ad}]] | {puan_hucreleri(o)} | {bicim_sayi(o["adim"]) if o.get("adim") is not None else "–"} | '
                 f'{sure(o["uyku_dk"] * 60) if o.get("uyku_dk") else "–"} | {str(o["dinlenme"]) + " bpm" if o.get("dinlenme") else "–"} | '
                 f'{str(dk) + T(" dk", " min") if dk else "–"} |')
    s += ['', T(f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_', f'_Last updated: {datetime.now(TZ):%Y-%m-%d %H:%M}_')]
    os.makedirs(NOTES, exist_ok=True)
    yaz(yol, '\n'.join(s) + '\n')


@kilitli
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

    s = [T(f'# Sağlık · {gun}', f'# Health · {gun}'), '',
         T('> Saatten otomatik gelir (saatin uygulaması → Health Connect → HC Webhook → sunucu). Elle düzenleme; her eşitlemede yeniden yazılır.',
           '> Synced automatically from the watch (watch app → Health Connect → HC Webhook → server). Do not edit manually; rewritten on every sync.'), '']

    c2 = db()
    tum = ozetler(c2, datetime.fromisoformat(gun).date(), 31)
    x = score.bilesenler(tum[-1], tum[:-1])
    with c2:   # input to learning: unweighted components for the day
        if x:
            c2.execute('INSERT OR REPLACE INTO puan_gun VALUES (?, ?)', (gun, json.dumps(x, sort_keys=True)))
        else:
            c2.execute('DELETE FROM puan_gun WHERE gun = ?', (gun,))
    puanla(c2, tum[-1], tum[:-1])
    c2.close()
    h, sk = tum[-1].get('hazirlik'), tum[-1].get('skor')
    if h:
        ad = {'hrv': T('gece HRV', 'night HRV'), 'dinlenme': T('gece nabzı', 'night heart rate'), 'sicaklik': T('gece sıcaklığı', 'night temperature'), 'uyku': T('uyku süresi', 'sleep duration'), 'kalite': T('uyku kalitesi', 'sleep quality'), 'yuk': T('dünkü yük', "yesterday's strain")}
        s += [T('## Puanlar', '## Scores'), T(f"- Toparlanma: **{h['puan']} / 100 · {h['durum']}**", f"- Recovery: **{h['puan']} / 100 · {sozcuk(h['durum'])}**"),
              T('- Toparlanma bileşenleri: ', '- Recovery components: ') + ', '.join(f"{ad[k]} {v}" for k, v in h['bilesen'].items())]
        if h['kalibre_gun'] < score.TABAN_GUN:
            s.append(T(f"- Gece HRV'si, nabzı ve sıcaklığı için kişisel taban oluşuyor ({h['kalibre_gun']}/{score.TABAN_GUN} gün); o zamana dek skor yalnız uykuya ve yüke dayanıyor.",
                       f"- Building personal baseline for night HRV, heart rate, and temperature ({h['kalibre_gun']}/{score.TABAN_GUN} days); until then the score relies only on sleep and strain."))
    if sk and sk['uyku'] is not None:
        s.append(T(f"- Uyku: **{sk['uyku']} / 100** ({sure(tum[-1]['uyku_dk'] * 60)} uyku, ihtiyaç {sure(sk['ihtiyac_dk'] * 60)}); uyku borcu {sure(sk['borc_dk'] * 60)}",
                   f"- Sleep: **{sk['uyku']} / 100** ({sure(tum[-1]['uyku_dk'] * 60)} sleep, need {sure(sk['ihtiyac_dk'] * 60)}); sleep debt {sure(sk['borc_dk'] * 60)}"))
    if sk and sk['yuk'] is not None:
        s += ([] if h else [T('## Puanlar', '## Scores')]) + [vir(T(f"- Yük: **{sk['yuk']} / 21** ({score.yuk_adi(sk['yuk'])}, aktif kaloriden tahmin)", f"- Strain: **{sk['yuk']} / 21** ({sozcuk(score.yuk_adi(sk['yuk']))}, estimated from active calories)"))]
    if h or sk:
        s.append('')

    hareket = []
    if turler['steps']:
        hareket.append(bin_(T(f"- Adım: **{sum(r.get('count', 0) for r in turler['steps']):,}**", f"- Steps: **{sum(r.get('count', 0) for r in turler['steps']):,}**")))
    if turler['distance']:
        hareket.append(T(f"- Mesafe: {sum(r.get('meters', 0) for r in turler['distance']) / 1000:.2f} km", f"- Distance: {sum(r.get('meters', 0) for r in turler['distance']) / 1000:.2f} km"))
    if turler['active_calories']:
        hareket.append(T(f"- Aktif kalori: {sum(r.get('calories', 0) for r in turler['active_calories']):.0f} kcal", f"- Active calories: {sum(r.get('calories', 0) for r in turler['active_calories']):.0f} kcal"))
    if turler['total_calories']:
        hareket.append(T(f"- Toplam kalori: {sum(r.get('calories', 0) for r in turler['total_calories']):.0f} kcal", f"- Total calories: {sum(r.get('calories', 0) for r in turler['total_calories']):.0f} kcal"))
    if turler['floors_climbed']:
        hareket.append(T(f"- Çıkılan kat: {sum(r.get('floors', 0) for r in turler['floors_climbed']):.0f}", f"- Floors climbed: {sum(r.get('floors', 0) for r in turler['floors_climbed']):.0f}"))
    if hareket:
        s += [T('## Hareket', '## Activity')] + hareket + ['']

    if turler['sleep']:
        s.append(T('## Uyku (bu sabah biten)', '## Sleep (ended this morning)'))
        for r in sorted(turler['sleep'], key=lambda r: r.get('session_end_time', '')):
            bit = zaman(r.get('session_end_time'))
            basla = bit - timedelta(seconds=r.get('duration_seconds', 0)) if bit else None
            satir = T(f"- {basla:%H:%M} → {bit:%H:%M}, toplam **{sure(r.get('duration_seconds', 0))}**", f"- {basla:%H:%M} → {bit:%H:%M}, total **{sure(r.get('duration_seconds', 0))}**") if bit else T('- Uyku', '- Sleep')
            evre = defaultdict(int)
            for e in r.get('stages') or []:
                evre[UYKU.get(str(e.get('stage')), 'bilinmiyor')] += e.get('duration_seconds', 0)
            if evre:
                satir += ' (' + ', '.join(f'{evre_adi(k)} {sure(v)}' for k, v in sorted(evre.items(), key=lambda x: -x[1])) + ')'
            s.append(satir)
        s.append('')

    kalp = []
    hr = seri(turler['heart_rate'], 'bpm')
    if hr:
        kalp.append(T(f'- Nabız: ort {hr[0]:.0f}, en düşük {hr[1]:.0f}, en yüksek {hr[2]:.0f} bpm', f'- Heart rate: avg {hr[0]:.0f}, low {hr[1]:.0f}, high {hr[2]:.0f} bpm'))
    if turler['resting_heart_rate']:
        kalp.append(T(f"- Dinlenme nabzı: {ort([r['bpm'] for r in turler['resting_heart_rate'] if 'bpm' in r]):.0f} bpm", f"- Resting heart rate: {ort([r['bpm'] for r in turler['resting_heart_rate'] if 'bpm' in r]):.0f} bpm"))
    hrv = seri(turler['heart_rate_variability'], 'rmssd_millis')
    if hrv:
        kalp.append(T(f'- HRV (RMSSD): ort {hrv[0]:.0f} ms', f'- HRV (RMSSD): avg {hrv[0]:.0f} ms'))
    spo2 = seri(turler['oxygen_saturation'], 'percentage')
    if spo2:
        kalp.append(T(f'- Kan oksijeni: ort %{spo2[0]:.0f}, en düşük %{spo2[1]:.0f}', f'- Blood oxygen: avg {spo2[0]:.0f}%, low {spo2[1]:.0f}%'))
    nefes = seri(turler['respiratory_rate'], 'rate')
    if nefes:
        kalp.append(T(f'- Solunum: ort {nefes[0]:.1f} /dk', f'- Breathing: avg {nefes[0]:.1f} /min'))
    deri = seri(turler['skin_temperature'], 'delta_celsius', 'avg_delta_celsius')
    if deri:
        kalp.append(T(f'- Cilt sıcaklığı sapması: ort {deri[0]:+.2f} °C', f'- Skin temperature delta: avg {deri[0]:+.2f} °C'))
    if turler['vo2_max']:
        kalp.append(f"- VO₂ max: {turler['vo2_max'][-1].get('ml_per_kg_per_min', 0):.1f}")
    if kalp:
        s += [T('## Kalp ve vücut', '## Heart and body')] + kalp + ['']

    if turler['exercise']:
        s.append(T('## Antrenmanlar', '## Workouts'))
        for r in sorted(turler['exercise'], key=lambda r: r.get('start_time', '')):
            t = zaman(r.get('start_time'))
            ad = T(EGZERSIZ_TR.get(egzersiz_adi(r.get('type', '')), egzersiz_adi(r.get('type', ''))), egzersiz_adi(r.get('type', '')))
            parca = [f"{t:%H:%M} {ad}", sure(r.get('duration_seconds', 0))]
            if r.get('distance_meters'):
                parca.append(f"{r['distance_meters'] / 1000:.2f} km")
            if r.get('avg_heart_rate_bpm'):
                parca.append(T(f"ort nabız {r['avg_heart_rate_bpm']}", f"avg HR {r['avg_heart_rate_bpm']}"))
            s.append('- ' + ', '.join(parca))
        s.append('')

    olcum = []
    for tur, alan, ad, birim in (('weight', 'kilograms', T('Kilo', 'Weight'), 'kg'), ('body_fat', 'percentage', T('Yağ oranı', 'Body fat'), '%'),
                                 ('hydration', 'liters', T('Su', 'Water'), 'L'), ('body_temperature', 'celsius', T('Bilek (cilt) sıcaklığı', 'Wrist (skin) temperature'), '°C'),
                                 ('blood_pressure', 'systolic', T('Tansiyon (büyük)', 'Blood pressure (systolic)'), 'mmHg')):
        if turler[tur]:
            deger = sum(r.get(alan, 0) for r in turler[tur]) if tur == 'hydration' else turler[tur][-1].get(alan, 0)
            olcum.append(f'- {ad}: {deger:.1f} {birim}')
    if turler['mindfulness']:
        olcum.append(T(f"- Nefes/farkındalık: {len(turler['mindfulness'])} oturum", f"- Breathing/mindfulness: {len(turler['mindfulness'])} sessions"))
    if olcum:
        s += [T('## Diğer ölçümler', '## Other measurements')] + olcum + ['']

    if plugin:
        s += plugin.note_lines(gun)
    s.append(T(f'_Son güncelleme: {datetime.now(TZ):%Y-%m-%d %H:%M}_', f'_Last updated: {datetime.now(TZ):%Y-%m-%d %H:%M}_'))
    yaz(yol, '\n'.join(s) + '\n')


if plugin:
    plugin.setup(TZ, DATA, db, zaman, sure, not_yaz, KEY, MAX_BODY)


ESKI_UC = {'durum': 'status', 'ozet': 'summary', 'geri': 'feedback'}   # older clients


def uc(yol):
    """'/health/summary' -> 'summary', '/health' -> '', anything else -> None."""
    if yol == KOK:
        return ''
    if not yol.startswith(KOK + '/'):
        return None
    return ESKI_UC.get(yol[len(KOK) + 1:], yol[len(KOK) + 1:])


def ham_sakla(govde):
    """Keeps the raw payload for troubleshooting: 'raw_days' days (null: forever, 0: never), and never fills the disk."""
    gun_say = AYAR['raw_days']
    if gun_say == 0 or shutil.disk_usage(DATA).free < 2**30:
        return
    simdi = datetime.now(TZ)
    klasor = os.path.join(RAW, f'{simdi:%Y-%m-%d}')
    if not os.path.isdir(klasor):
        os.makedirs(klasor)
        if gun_say:
            sinir = (simdi - timedelta(days=gun_say)).date().isoformat()
            for eski in os.listdir(RAW):
                if re.fullmatch(r'\d{4}-\d\d-\d\d', eski) and eski < sinir:
                    shutil.rmtree(os.path.join(RAW, eski), ignore_errors=True)
    with gzip.open(os.path.join(klasor, f'{simdi:%H%M%S-%f}.json.gz'), 'wb') as f:
        f.write(govde)


class Sunucu(ThreadingHTTPServer):
    daemon_threads = True
    yer = threading.BoundedSemaphore(EN_COK_ISTEK)
    bekle = 2           # seconds a new request waits for a free place

    def process_request(self, istek, adres):
        if not self.yer.acquire(timeout=self.bekle):
            return self.shutdown_request(istek)
        try:
            super().process_request(istek, adres)
        except BaseException:
            self.yer.release()
            raise

    def process_request_thread(self, istek, adres):
        try:
            super().process_request_thread(istek, adres)
        finally:
            self.yer.release()

    def handle_error(self, istek, adres):
        print('request failed:', type(sys.exc_info()[1]).__name__, file=sys.stderr)


class Isleyici(BaseHTTPRequestHandler):
    timeout = 15        # seconds a silent connection may stay open
    govde_yeri = threading.BoundedSemaphore(2)

    def _cevap(self, kod, govde):
        b = json.dumps(govde).encode()
        self.send_response(kod)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def _yetkili(self):
        # Compared as bytes: compare_digest refuses text with non-ASCII characters.
        return hmac.compare_digest(self.headers.get('x-api-key', '').encode('utf-8', 'replace'), KEY.encode())

    def _govde(self, n):
        """Reads the body within 60 seconds in total, or returns None."""
        parcalar, son = [], time.monotonic() + 60
        while n > 0:
            p = self.rfile.read1(min(n, 65536)) if time.monotonic() < son else b''
            if not p:
                return None
            parcalar.append(p)
            n -= len(p)
        return b''.join(parcalar)

    def do_GET(self):
        self._dene(self._get)

    def do_POST(self):
        self._dene(self._post)

    def _dene(self, f):
        try:
            f()
        except OSError:         # the other side closed the connection or went silent
            self.close_connection = True
        except Exception as e:
            print('request failed:', type(e).__name__, file=sys.stderr)
            self._cevap(500, {'ok': False})

    def _get(self):
        yol, _, sorgu = self.path.partition('?')
        if uc(yol) == 'status':
            return self._cevap(200, {'ok': True})
        if plugin and plugin.get(self, yol, sorgu):
            return
        if uc(yol) != 'summary':
            return self._cevap(404, {'ok': False})
        if not self._yetkili():
            return self._cevap(401, {'ok': False})
        n = 30
        for parca in sorgu.split('&'):
            if parca.startswith(('gun=', 'days=')):
                try:
                    n = max(1, min(366, int(parca.partition('=')[2])))
                except ValueError:
                    pass
        self._cevap(200, ozet(n))

    def _post(self):
        yol = self.path.partition('?')[0]
        if plugin and plugin.post(self, yol):
            return
        if uc(yol) not in ('', 'feedback'):
            return self._cevap(404, {'ok': False})
        if not self._yetkili():
            return self._cevap(401, {'ok': False})
        n = self.headers.get('Content-Length') or ''
        if not re.fullmatch(r'[0-9]{1,9}', n):
            return self._cevap(411, {'ok': False})
        if not 0 < int(n) <= MAX_BODY:
            return self._cevap(413, {'ok': False})
        with self.govde_yeri:
            govde = self._govde(int(n))
            if govde is None:
                return self._cevap(408, {'ok': False})
            with KILIT:
                try:
                    payload = oku_json(govde)
                except ValueError:
                    return self._cevap(400, {'ok': False})
                if uc(yol) == 'feedback':
                    try:
                        geri_kaydet(payload['gun'], payload['kaynak'], payload['deger'])
                    except (KeyError, TypeError, ValueError):
                        return self._cevap(400, {'ok': False})
                    return self._cevap(200, {'ok': True})
                if payload.get('test') is True:
                    return self._cevap(200, {'ok': True, 'test': True})
                ham_sakla(govde)
                gunler, atilan = isle(payload)
        self._cevap(200, {'ok': True, 'gunler': sorted(gunler), 'dropped': atilan})

    def log_message(self, fmt, *args):
        sys.stderr.write('%s %s\n' % (time.strftime('%F %T'), fmt % args))


if __name__ == '__main__':
    os.umask(0o077)      # health data is for this user only
    komut = sys.argv[1] if len(sys.argv) > 1 else ''
    if komut == 'rebuild':                              # write all notes again
        c = db()
        for (gun,) in c.execute('SELECT DISTINCT gun FROM kayit ORDER BY gun').fetchall():
            not_yaz(gun)
            hafta_yaz(gun)
        durum_yaz()
    elif komut == 'sources':                            # which apps sent which data types
        kaynaklari_yaz()
    elif komut == 'feedback' and len(sys.argv) == 5:    # receiver.py feedback 2026-01-15 huawei 62
        geri_kaydet(sys.argv[2], sys.argv[3], int(sys.argv[4]))
    elif komut == 'ping':                               # is the running service answering?
        for _ in range(20):
            try:
                urllib.request.urlopen(f'http://127.0.0.1:{PORT}{KOK}/status', timeout=2).close()
                sys.exit(0)
            except OSError:
                time.sleep(0.5)
        sys.exit(1)
    elif komut == 'notes-path':                         # used by install.sh
        print(NOTES)
    elif komut:
        sys.exit('commands: rebuild, sources, notes-path, feedback DAY feeling|huawei VALUE, ping')
    else:
        if len(KEY) < 16:
            sys.exit('The key file is empty or too short; run install.sh to create a new key.')
        os.makedirs(RAW, exist_ok=True)
        Sunucu(('127.0.0.1', PORT), Isleyici).serve_forever()
