# Sağlık Paneli (Health Panel)

[Türkçe](README.md) · **English**

A small self-hosted system that collects your Huawei watch data on your own server, turns it into daily **recovery, sleep and strain** scores, and shows them in the macOS menu bar. Scores are relative to your own baseline, and the weights adapt to you as you answer "How are you today?".

> The app interface and the generated notes are in Turkish for now; this guide covers the whole setup in English.

<img src="docs/panel.png" width="392" alt="Menu bar panel with demo data">

*The data in the screenshot is made up (the app's demo mode).*

> Not a medical device and not medical advice. Not affiliated with Huawei or WHOOP; the formulas and weights belong to this project.

## How it works

```
Huawei watch → Huawei Health → Health Sync → Health Connect → HC Webhook → your server → Mac panel
                          (Android phone)                                  puan.py       + Markdown notes
```

| Part | What it does |
|---|---|
| `sunucu/alici.py` | Receives data from the phone, stores it in SQLite, writes daily and weekly Markdown notes |
| `sunucu/puan.py` | Computes the scores and learns from feedback |
| `mac/` | SwiftUI menu bar app |

The server uses only the Python standard library. Your data stays on your server; the Mac app also contacts Open-Meteo for weather, and only if you set a city.

## Requirements

- An Android 12+ phone and a Huawei watch (tested with the Huawei Watch Fit 4 Pro). Another brand? → [Connecting other watches](docs/watches.md)
- [Health Sync](https://healthsync.app) (paid, with a trial) and [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) (open source)
- A Linux server with systemd and Python 3.10+, reachable from the internet
- macOS 14+ with Xcode or the Command Line Tools (Swift 6)

To look at the panel first: install the app (step 4) and turn on **Demo veriler** (demo data) in the gear menu. No server needed.

## Setup

### 1. Install the server

On the server:

```bash
git clone https://github.com/mcskny/saglik-paneli.git
```

```bash
cd saglik-paneli/sunucu && ./kur.sh
```

The script copies the files to `~/saglik`, generates a random key and starts the `saglik-alici` service (it asks for `sudo`). Check it:

```bash
curl http://127.0.0.1:8787/saglik/durum
```

You should see `{"ok": true}`. Then read your key; steps 3 and 4 need it:

```bash
cat ~/saglik/anahtar
```

Optional settings live in `~/saglik/ayar.json`: `saat_dilimi` (time zone), `kalkis` (target wake-up time), `yas` (age), `kaynaklar` (accepted source apps). Run `sudo systemctl restart saglik-alici` after a change.

### 2. Add HTTPS

The service only listens on `127.0.0.1`, so expose it over HTTPS. Install [Caddy](https://caddyserver.com/docs/install) and add this to `/etc/caddy/Caddyfile`:

```
YOUR-DOMAIN {
	handle /saglik* {
		reverse_proxy 127.0.0.1:8787
	}
	handle {
		respond 404
	}
}
```

```bash
sudo systemctl reload caddy
```

Ports 80 and 443 must be open. No domain? Use [sslip.io](https://sslip.io): for the IP `203.0.113.10` the address is `203-0-113-10.sslip.io`. From another device, open `https://YOUR-DOMAIN/saglik/durum` and check that you see `{"ok": true}`.

### 3. Connect the phone

1. **Huawei Health:** pair the watch; turn on sleep and heart rate tracking.
2. **Health Sync:** choose Huawei Health as the source and Health Connect as the destination; enable sleep, heart rate, HRV, oxygen, temperature, steps, calories and workouts.
3. **HC Webhook:**
   - URL: `https://YOUR-DOMAIN/saglik`
   - Header: `x-api-key`, with the key from step 1
   - Select all data types and grant the Health Connect permissions, including background access
   - Set the resolution of steps, distance and calories to **Full**, otherwise the hourly step chart stays empty
   - Set the interval to 30 minutes
4. Turn off battery restrictions for Health Sync and HC Webhook.
5. If the phone's own health app writes to Health Connect, revoke that permission; steps could be counted twice.

Run a manual sync in HC Webhook. A note for today should appear under `~/saglik/kasa/notes/saglik/` on the server.

### 4. Install the Mac app

On the Mac:

```bash
git clone https://github.com/mcskny/saglik-paneli.git
```

```bash
cd saglik-paneli/mac && ./kur.sh
```

The first run creates `~/.config/saglik-paneli/ayar.json` and stops. Put your server address (`https://YOUR-DOMAIN/saglik`) and key in it, then run the same command again. The app is built, installed as `~/Applications/Sağlık.app` and starts at login.

| Setting | Meaning |
|---|---|
| `sunucu`, `anahtar` | Server address and key; required |
| `yas` | Age, for the estimated maximum heart rate |
| `sehir`, `enlem`, `boylam` | City, latitude, longitude for weather; remove them to hide the row and make no request |
| `notKlasoru` | Optional folder with the synced notes; shows the "Notu aç" (open note) button |

## Editing the panel

Press **Düzenle** (edit) at the bottom of the panel: move cards with the arrows, remove them with minus, bring them back with plus. The small tiles are ordered separately. **Varsayılan** restores the default layout.

In the Uyku (sleep) tab of the trend chart, hover over a sleep stage to highlight it and see its duration.

## Scores

**Recovery (0–100)**, with the starting weights:

| Component | Weight | How it is read |
|---|---|---|
| Night HRV | 38 | Against your own average |
| Sleep duration | 28 | Against that night's need (8 h + sleep debt + strain) |
| Night heart rate | 10 | Against your own average; counts less on nights with few samples |
| Sleep quality | 9 | Deep + REM time; time awake lowers it |
| Yesterday's strain | 8 | Against your own usual day |
| Night wrist temperature | 7 | Only lowers the score when above your usual |

- **Personal baseline:** the last 30 days, with recent nights weighing more. It needs at least 4 nights; until then the score relies on sleep.
- **Sleep (0–100):** duration 65, quality 20, bedtime regularity 15.
- **Strain (0–21):** estimated from active calories, because heart rate arrives too sparsely through this chain. Strength training that you do not start on the watch is under-counted.

### How it improves over time

Answer **"Bugün nasılsın?"** (How are you today?) in the panel: Çok kötü, Kötü, Orta, İyi, Çok iyi (very bad to very good). You can also enter Huawei Health's readiness score on the server:

```bash
python3 -I ~/saglik/alici.py geri 2026-01-15 huawei 62
```

After 8 days of feedback the system fits the weights to your answers. The model is tested by predicting each day without having seen it, and is used only if it beats the starting weights by at least 7%. Each day is scored using only earlier answers, so past scores do not shift. Answering before you look at the score gives better results.

## Troubleshooting

| Symptom | Check |
|---|---|
| The server returns 401 | Does `x-api-key` match `~/saglik/anahtar`? |
| The server returns 200 but nothing shows up | `python3 -I ~/saglik/alici.py kaynaklar`: is your app listed under "Elenen" (rejected)? |
| Only steps arrive | Health Sync's connection to Huawei Health; the first sync can take hours |
| Data does not arrive on its own | HC Webhook's background permission and battery restrictions |
| The panel says "Ayar dosyası eksik" | Is `~/.config/saglik-paneli/ayar.json` valid JSON? Fix it and reopen the app |
| No score | That day's sleep data has not arrived yet |

Server log: `journalctl -u saglik-alici -n 50`. To regenerate all notes: `python3 -I ~/saglik/alici.py yeniden`.

## Development

```bash
cd sunucu && python3 -m unittest -v
```

```bash
cd mac && swift build && .build/debug/SaglikMenu --onizleme demo panel.png
```

Keys, settings and databases are in `.gitignore`; do not add them to the repository.

## License

[GPL-3.0](LICENSE)
