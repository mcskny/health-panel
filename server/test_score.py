"""Run in server/: python3 -m unittest -v. All data is made up."""
import json
import random
import unittest
from datetime import date, timedelta

import score


def gun(i):
    return (date(2020, 1, 1) + timedelta(days=i)).isoformat()


def gece(i, **ek):
    o = {'gun': gun(i), 'uyku_dk': 450, 'uyku_bas': f'{gun(i)}T00:30:00+03:00', 'uyku_evre': {'derin': 90, 'REM': 100, 'hafif': 260, 'uyanık': 15},
         'hrv_gece': 45 + i % 5, 'nabiz_gece': 60 + i % 3, 'nabiz_gece_n': 8, 'sicaklik_gece': 34.8 + (i % 4) / 10, 'aktif_kcal': 200 + 40 * (i % 5)}
    o.update(ek)
    return o


def etiketler(n, agirlik, kayma=0, gurultu=8):
    e = []
    for i in range(n):
        x = {'b': {k: score.sinirla(random.gauss(60, 24)) for k in score.AGIRLIK}, 'g': {k: 1 for k in score.AGIRLIK}}
        y = score.birlestir(x, agirlik, kayma) + random.gauss(0, gurultu)
        e.append((gun(i), 'his', max(1, min(5, round((y + 10) / 20))), json.dumps(x)))
    return e


class Puanlar(unittest.TestCase):
    def setUp(self):
        random.seed(4)
        self.onceki = [gece(i) for i in range(20)]

    def test_kisa_uyku_yuksek_kalite_almaz(self):
        u = score.uyku_puani(gece(20, uyku_dk=240, uyku_evre={'derin': 60, 'REM': 50, 'hafif': 130}), self.onceki)
        self.assertLess(u['bilesen']['kalite'], 65)
        self.assertLess(u['puan'], 50)

    def test_dunku_yuk_kisisel_ortalamaya_gore(self):
        def y(kcal):
            return score.bilesenler(gece(20), self.onceki[:-1] + [gece(19, aktif_kcal=kcal)])['b']['yuk']
        self.assertGreater(y(80), y(280))
        self.assertGreater(y(280), y(700))
        self.assertLess(abs(y(280) - 60), 10)

    def test_kotu_gece_puani_dusurur(self):
        iyi = score.hazirlik(gece(20), self.onceki)['puan']
        kotu = score.hazirlik(gece(20, hrv_gece=34, nabiz_gece=70, sicaklik_gece=35.9), self.onceki)['puan']
        self.assertLess(kotu, iyi - 15)

    def test_watch_without_hrv_still_gets_a_score(self):
        # Xiaomi, Amazfit, Samsung, Garmin: sleep arrives, HRV does not.
        yok = {'hrv_gece': None, 'nabiz_gece': None, 'nabiz_gece_n': 0, 'sicaklik_gece': None}
        onceki = [gece(i, **yok) for i in range(20)]
        iyi = score.hazirlik(gece(20, **yok), onceki)
        kisa = score.hazirlik(gece(20, uyku_dk=260, uyku_evre=None, **yok), onceki)
        self.assertEqual(set(iyi['bilesen']), {'uyku', 'kalite', 'yuk'})
        self.assertEqual(set(kisa['bilesen']), {'uyku', 'yuk'})
        self.assertLess(kisa['puan'], iyi['puan'] - 20)

    def test_veri_yoksa_puan_yok(self):
        o = score.puanla({'gun': gun(20)}, [])
        self.assertNotIn('hazirlik', o)
        self.assertNotIn('skor', o)


class Ogrenme(unittest.TestCase):
    def setUp(self):
        random.seed(4)

    def test_az_geri_bildirimle_degismez(self):
        m = score.model(etiketler(score.GERI_GUN - 1, score.AGIRLIK, -30), '2099-01-01')
        self.assertFalse(m['etkin'])
        self.assertEqual(m['agirlik'], score.AGIRLIK)

    def test_farkli_kisiye_uyar(self):
        kisi = dict(score.AGIRLIK, hrv=12, uyku=65)
        m = score.model(etiketler(60, kisi, -10), '2099-01-01')
        self.assertTrue(m['etkin'])
        self.assertGreater(m['agirlik']['uyku'] / m['agirlik']['hrv'], score.AGIRLIK['uyku'] / score.AGIRLIK['hrv'])
        self.assertLess(m['hata_sonra'], m['hata_once'])

    def test_gun_kendi_cevabini_gormez(self):
        e = etiketler(30, score.AGIRLIK, -20)
        self.assertEqual(score.model(e, gun(10)), score.model(e[:10], '2099-01-01'))


if __name__ == '__main__':
    unittest.main()
