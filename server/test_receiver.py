"""End-to-end test of the receiver in a temporary folder, with made-up data."""
import contextlib
import io
import json
import os
import tempfile
import unittest

EV = tempfile.TemporaryDirectory()
os.environ['HEALTH_DATA'] = EV.name
with open(os.path.join(EV.name, 'key'), 'w') as f:
    f.write('test')
with open(os.path.join(EV.name, 'config.json'), 'w') as f:
    json.dump({'sources': ['com.example.watch']}, f)

import receiver  # noqa: E402


def adim(kaynak, kimlik, sayi):
    return {'count': sayi, 'start_time': '2020-01-05T10:00:00+03:00', 'end_time': '2020-01-05T10:10:00+03:00',
            'metadata': {'id': kimlik, 'data_origin': kaynak}}


class Alici(unittest.TestCase):
    def test_kaynak_ayari_ve_elenenler(self):
        receiver.isle({'steps': [adim('com.example.watch', 'a', 100), adim('com.other.app', 'b', 900)]})
        c = receiver.db()
        self.assertEqual(receiver.gun_ozeti(receiver.gun_turleri(c, '2020-01-05'), '2020-01-05')['adim'], 100)
        c.close()
        cikti = io.StringIO()
        with contextlib.redirect_stdout(cikti):
            receiver.kaynaklari_yaz()
        self.assertIn('com.other.app: steps', cikti.getvalue())

    def test_bolunen_gece_tek_uyku(self):
        def uyku(bit, sn):
            return {'session_end_time': bit, 'duration_seconds': sn, 'stages': []}
        t = {'sleep': [uyku('2020-01-06T03:00:00+03:00', 7200), uyku('2020-01-06T08:00:00+03:00', 16200), uyku('2020-01-06T15:00:00+03:00', 3600)]}
        a, b = receiver.ana_uyku(t)
        self.assertEqual((a.strftime('%H:%M'), b.strftime('%H:%M')), ('01:00', '08:00'))

    def test_paths(self):
        self.assertEqual([receiver.uc(y) for y in ('/health', '/health/summary', '/health/ozet', '/healthy', '/x')],
                         ['', 'summary', 'summary', None, None])

    def test_notes_are_english(self):
        receiver.isle({'steps': [adim('com.example.watch', 'c', 4200)]})
        with open(os.path.join(receiver.NOTES, '2020-01-05.md')) as f:
            metin = f.read()
        self.assertIn('Steps', metin)
        self.assertNotRegex(metin, '[çğışÇĞİŞ]')


if __name__ == '__main__':
    unittest.main()
