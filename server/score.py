"""Daily scores: recovery (0-100), sleep (0-100), strain (0-21) and sleep debt.

Not a medical measurement; it shows direction relative to the person's own average.
Strain is estimated from active calories, not heart rate: the watch passes on heart rate only about once an hour.
Input: the dictionaries of receiver.gun_ozeti(). 'onceki' holds earlier days, oldest first, without today.

It improves over time in two ways:
1. Personal baseline: every night updates the average and the usual variation; a signal weighs little at first and more as nights add up.
2. Feedback: how the user feels (1-5) and the Huawei score move the weights from the starting values towards the person (model()).
   The result is used only if it predicts days it has not seen better than the starting weights do.
"""
import json
import math
from functools import lru_cache
from datetime import datetime

TEMEL_UYKU = 480        # min: nightly need without debt or strain
DERIN_REM_HEDEF = 192   # min: 40% of an 8-hour sleep
VERIM_HEDEF = 0.95      # share of time in bed spent asleep; below this, quality drops
UYKU_TABANI = 180       # min: the sleep duration component is 0 here
BORC_GECE = 7           # nights that count towards sleep debt
BORC_GERI_ODEME = 60    # min: most debt added to one night's need
TABAN_GUN = 4           # earlier nights needed for night HRV / heart rate / temperature
TABAN_YARI = 15         # days: a night this old counts half in the baseline
AGIRLIK = {'hrv': 38, 'uyku': 28, 'dinlenme': 10, 'kalite': 9, 'yuk': 8, 'sicaklik': 7}   # before learning
OLAGAN = {'hrv': 0.10, 'dinlenme': 3.0, 'sicaklik': 0.25, 'yuk': 3.0}   # assumed night-to-night variation while data is scarce (HRV is logarithmic)
GERI_GUN = 8            # days of feedback needed before learning weights
GERI_SON = 90           # most recent feedback days used
KAYNAKLAR = {'his': (1, 5), 'huawei': (0, 100)}
YUK_KCAL = 500          # active kcal scale: 350 kcal ~ 10.6; 700 kcal ~ 15.8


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
    """Net shortfall of recent nights (min). Extra sleep reduces debt but never below zero; nights without data are skipped."""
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
        # Uses duration, not share: a share makes a short sleep look better than it was. Time awake lowers the score.
        uyanik = sum(evre.get(k, 0) for k in ('uyanık', 'yatakta uyanık', 'yatak dışı'))
        verim = o['uyku_dk'] / (o['uyku_dk'] + uyanik)
        b['kalite'] = sinirla((evre.get('derin', 0) + evre.get('REM', 0)) / DERIN_REM_HEDEF * 100) * min(1, verim / VERIM_HEDEF)
        a['kalite'] = 20
    gecmis = [y for y in map(yatis_dk, onceki[-7:]) if y is not None]
    if len(gecmis) >= 3 and yatis_dk(o) is not None:
        # The first 30 min of deviation are free; 3.5 hours gives 0.
        b['duzen'], a['duzen'] = sinirla(100 - max(0, abs(yatis_dk(o) - ort(gecmis)) - 30) / 1.8), 15
    return {'puan': round(sum(b[k] * a[k] for k in b) / sum(a.values())), 'ihtiyac_dk': gerek,
            'bilesen': {k: round(v) for k, v in b.items()}}


def taban_z(deger, gecmis, olagan):
    """How many usual variations the value is from the personal baseline. gecmis: [(days ago, value)]."""
    w = [0.5 ** (g / TABAN_YARI) for g, _ in gecmis]
    m = sum(a * v for a, (_, v) in zip(w, gecmis)) / sum(w)
    # The assumed variation is mixed in with the weight of 5 nights; the person's own variation takes over as nights add up.
    s2 = (5 * olagan ** 2 + sum(a * (v - m) ** 2 for a, (_, v) in zip(w, gecmis))) / (5 + sum(w))
    return (deger - m) / math.sqrt(s2)


def bilesenler(o, onceki):
    """Recovery components (0-100), weight factors (0-1: trust in the signal) and the number of baseline nights."""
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
        # Only a higher temperature lowers the score; a cool night is neither good nor bad.
        b[k] = sinirla(60 + 20 * z if k == 'hrv' else 60 - 20 * z if k == 'dinlenme' else 70 - 20 * max(0, z - 0.5))
        g[k] = len(t[k]) / (len(t[k]) + 3)
    if 'dinlenme' in g:
        g['dinlenme'] *= min(1, o.get('nabiz_gece_n', 0) / 6)   # the watch passes on heart rate 3-10 times a night
    u = uyku_puani(o, onceki)
    if u:
        b['uyku'] = u['bilesen']['sure']
        if 'kalite' in u['bilesen']:
            b['kalite'] = u['bilesen']['kalite']
    dun = yuk(onceki[-1]) if onceki else None
    yukler = [(len(onceki) - i, y) for i, y in enumerate(map(yuk, onceki[:-1])) if y is not None]
    if dun is not None and len(yukler) >= TABAN_GUN:
        # Against the person's usual day: usual is 60, a rest day higher, a hard day lower.
        b['yuk'], g['yuk'] = sinirla(60 - 20 * taban_z(dun, yukler, OLAGAN['yuk'])), len(yukler) / (len(yukler) + 3)
    if 'uyku' not in b and 'hrv' not in b:
        return None
    return {'b': {k: round(v, 1) for k, v in b.items()}, 'g': {k: round(g.get(k, 1), 3) for k in b},
            'taban': min(len(t['hrv']), len(t['dinlenme']))}


def birlestir(x, agirlik=AGIRLIK, kayma=0):
    a = {k: agirlik[k] * x['g'][k] for k in x['b']}
    return sum(x['b'][k] * a[k] for k in a) / sum(a.values()) + kayma


def geri_puan(kaynak, deger):
    """Converts feedback to 0-100: feeling 1-5 -> 10, 30, 50, 70, 90."""
    return deger * 20 - 10 if kaynak == 'his' else deger


def coz(A, y):
    """Small linear system (Gauss with pivoting)."""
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
ONEM = {'his': 1.0, 'huawei': 0.5}   # the feeling is what we want to predict; Huawei is a second opinion


def uydur(satirlar, agirlik_ogren):
    """Ridge fit tied to the starting weights. satirlar: [(day, source, y, x)] -> (weights, {source: offset})."""
    m = len(ADLAR)
    A = [[0.0] * (m + 2) for _ in range(m + 2)]
    v = [0.0] * (m + 2)
    for i in range(m):
        A[i][i] = 600 if agirlik_ogren else 1e9   # weight changes are pulled back to the start, allowing about 50%
    A[m][m] = A[m + 1][m + 1] = 1.5               # the offset is pulled to zero, allowing about 10 points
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
    # Each day is predicted by a model that never saw it; a model that memorizes loses here.
    adaylar = []
    for ogren in (False, True):
        disi = {g: uydur([s for s in satirlar if s[0] != g], ogren) for g in gunler}
        adaylar.append((hata(lambda g, k, x: birlestir(x, disi[g][0], disi[g][1][k])), ogren))
    if adaylar[1][0] > 0.97 * adaylar[0][0]:
        adaylar.pop()   # changing the weights is not clearly better than an offset alone
    en_iyi, ogren = min(adaylar)
    if en_iyi > 0.93 * hata(lambda g, k, x: birlestir(x)):
        return sonuc
    w, kay = uydur(satirlar, ogren)
    say = {k: sum(ONEM[k] for s in satirlar if s[1] == k) for k in ONEM}
    sonuc.update(agirlik=w, kayma=sinirla(sum(kay[k] * say[k] for k in say) / top, -15, 15), etkin=True, hata_sonra=round(en_iyi, 1))
    return sonuc


def model(etiketler, gun):
    """Learns only from feedback before 'gun': past scores never change and a day never sees its own answer."""
    e = [x for x in etiketler if x[0] < gun]
    son = sorted({x[0] for x in e})[-GERI_SON:]
    return _model(tuple(x for x in e if x[0] in set(son)))


def hazirlik(o, onceki, m=None):
    """Recovery. Key names are kept for the Mac apps; 'dinlenme' is the heart rate during sleep."""
    x = bilesenler(o, onceki)
    if not x:
        return None
    m = m or _model(())
    puan = round(sinirla(birlestir(x, m['agirlik'], m['kayma'])))
    durum = 'Hazırsın' if puan >= 80 else 'İyi' if puan >= 65 else 'Orta' if puan >= 45 else 'Dinlenme günü'
    return {'puan': puan, 'durum': durum, 'bilesen': {k: round(v) for k, v in x['b'].items()}, 'kalibre_gun': x['taban'],
            'ogrenme': {k: m[k] for k in ('geri_gun', 'gerek_gun', 'etkin', 'hata_once', 'hata_sonra') if k in m}}


def puanla(o, onceki, m=None):
    """Adds 'hazirlik' (recovery) and 'skor' (sleep, strain, debt) to the day's dictionary."""
    h, u, y = hazirlik(o, onceki, m), uyku_puani(o, onceki), yuk(o)
    if h:
        o['hazirlik'] = h
    if u or y is not None:
        o['skor'] = {'uyku': u and u['puan'], 'uyku_bilesen': u and u['bilesen'], 'ihtiyac_dk': u and u['ihtiyac_dk'],
                     'yuk': y, 'borc_dk': borc(onceki + [o])}
    return o
