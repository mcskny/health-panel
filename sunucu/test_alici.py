"""Alıcının uçtan uca sınaması: geçici klasörde, uydurma veriyle."""
import contextlib
import io
import json
import os
import tempfile
import unittest

EV = tempfile.TemporaryDirectory()
os.makedirs(os.path.join(EV.name, 'saglik'))
os.environ['HOME'] = EV.name
with open(os.path.join(EV.name, 'saglik', 'anahtar'), 'w') as f:
    f.write('deneme')
with open(os.path.join(EV.name, 'saglik', 'ayar.json'), 'w') as f:
    json.dump({'kaynaklar': ['com.ornek.saat']}, f)

import alici  # noqa: E402


def adim(kaynak, kimlik, sayi):
    return {'count': sayi, 'start_time': '2020-01-05T10:00:00+03:00', 'end_time': '2020-01-05T10:10:00+03:00',
            'metadata': {'id': kimlik, 'data_origin': kaynak}}


class Alici(unittest.TestCase):
    def test_kaynak_ayari_ve_elenenler(self):
        alici.isle({'steps': [adim('com.ornek.saat', 'a', 100), adim('com.baska.uygulama', 'b', 900)]})
        c = alici.db()
        self.assertEqual(alici.gun_ozeti(alici.gun_turleri(c, '2020-01-05'), '2020-01-05')['adim'], 100)
        c.close()
        cikti = io.StringIO()
        with contextlib.redirect_stdout(cikti):
            alici.kaynaklari_yaz()
        self.assertIn('com.baska.uygulama: steps', cikti.getvalue())

    def test_bolunen_gece_tek_uyku(self):
        def uyku(bit, sn):
            return {'session_end_time': bit, 'duration_seconds': sn, 'stages': []}
        t = {'sleep': [uyku('2020-01-06T03:00:00+03:00', 7200), uyku('2020-01-06T08:00:00+03:00', 16200), uyku('2020-01-06T15:00:00+03:00', 3600)]}
        a, b = alici.ana_uyku(t)
        self.assertEqual((a.strftime('%H:%M'), b.strftime('%H:%M')), ('01:00', '08:00'))


if __name__ == '__main__':
    unittest.main()
