# Health Panel

**English** · [Türkçe](README.tr.md)

A small self-hosted system that collects your smartwatch data on your own server, turns it into daily **recovery, sleep and strain** scores, and shows them in the macOS menu bar. Scores are relative to your own baseline, and the weights adapt to you as you answer "How are you feeling today?".

<img src="docs/panel.png" width="392" alt="Menu bar panel with demo data">

*The data in the screenshot is made up (the app's demo mode).*

> Not a medical device and not medical advice. Not affiliated with WHOOP or any watch maker; the formulas and weights belong to this project.

## How it works

```
Your watch → its phone app → Health Connect → HC Webhook → your server → Mac panel
             (Android phone)                               score.py      + Markdown notes
```

| Part | What it does |
|---|---|
| `server/receiver.py` | Receives data from the phone, stores it in SQLite, writes daily and weekly Markdown notes |
| `server/score.py` | Computes the scores and learns from feedback |
| `mac/` | SwiftUI menu bar app |

The server uses only the Python standard library. Your data stays on your server; the Mac app also contacts Open-Meteo for weather, and only if you set a city.

## Requirements

- An Android 12+ phone and a watch or band whose app can write to Health Connect: Huawei, Honor, Xiaomi, Amazfit, Samsung, Pixel/Fitbit, Garmin, OnePlus and others. **[See what your brand sends and how to connect it](docs/watches.md)**
- [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) (open source); Huawei watches also need [Health Sync](https://healthsync.app) (paid, with a trial)
- A Linux server with systemd and Python 3.10+, reachable from the internet
- macOS 14+ with Xcode or the Command Line Tools (Swift 6)

To look at the panel first: install the app (step 4) and turn on **Demo data** in the gear menu. No server needed.

## Setup

### 1. Install the server

On the server:

```bash
git clone https://github.com/mcskny/health-panel.git
```

```bash
cd health-panel/server && ./install.sh
```

The script copies the files to `~/health-panel-data`, generates a random key and starts the `health-panel` service (it asks for `sudo`). Check it:

```bash
curl http://127.0.0.1:8787/health/status
```

You should see `{"ok": true}`. Then read your key; steps 3 and 4 need it:

```bash
cat ~/health-panel-data/key
```

Optional settings live in `~/health-panel-data/config.json`: `language` of the notes (`en` or `tr`), `timezone`, `wake_time`, `age` and `sources` (accepted source apps). `raw_days` says how long raw payloads are kept for troubleshooting (`0`: never, `null`: forever). Run `sudo systemctl restart health-panel` after a change. If you change `vault` or `notes_path`, run `./install.sh` again instead: the service may write only to the folders set there.

### 2. Add HTTPS

The service only listens on `127.0.0.1`, so expose it over HTTPS. Install [Caddy](https://caddyserver.com/docs/install) and add this to `/etc/caddy/Caddyfile`:

```
YOUR-DOMAIN {
	handle /health* {
		request_body {
			max_size 5MB
		}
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

Ports 80 and 443 must be open. No domain? Use [sslip.io](https://sslip.io): for the IP `203.0.113.10` the address is `203-0-113-10.sslip.io`. From another device, open `https://YOUR-DOMAIN/health/status` and check that you see `{"ok": true}`.

### 3. Connect the phone

1. **Your watch's app → Health Connect:** follow your brand's section in [Setup by watch brand](docs/watches.md). In short:

   | Watch | Do this |
   |---|---|
   | Huawei | Install Health Sync; source Huawei Health, destination Health Connect |
   | Honor, Xiaomi, Amazfit, Samsung, Pixel/Fitbit, Garmin, OnePlus... | Turn on Health Connect in the watch's own app |

2. **`sources`:** for any brand other than Huawei, put your app's package name in `~/health-panel-data/config.json` on the server and restart the service. The brand page lists the names.
3. **HC Webhook:**
   - URL: `https://YOUR-DOMAIN/health`
   - Header: `x-api-key`, with the key from step 1
   - Select all data types and grant the Health Connect permissions, including background access
   - Set the resolution of steps, distance and calories to **Full**, otherwise the hourly step chart stays empty
   - Set the interval to 30 minutes
4. Turn off battery restrictions for HC Webhook, your watch's app and Health Sync if you use it.
5. If a second app, such as the phone's own health app, also writes to Health Connect, revoke its permission; steps could be counted twice.

Run a manual sync in HC Webhook. A note for today should appear under `~/health-panel-data/vault/notes/health/` on the server.

### 4. Install the Mac app

On the Mac:

```bash
git clone https://github.com/mcskny/health-panel.git
```

```bash
cd health-panel/mac && ./install.sh
```

The first run creates `~/.config/health-panel/config.json` and stops. Put your server address (`https://YOUR-DOMAIN/health`) and key in it, then run the same command again. The app is built, installed as `~/Applications/Health Panel.app` and starts at login.

| Setting | Meaning |
|---|---|
| `server`, `key` | Required |
| `age` | For the estimated maximum heart rate |
| `city`, `latitude`, `longitude` | For the weather row; remove them to hide the row and make no request |
| `notesFolder` | Optional folder with the synced notes; shows the "Open note" button |

The app opens in English; choose Turkish under **Language / Dil** in the gear menu.

## Updating

You do not need to visit GitHub. The app checks for a new version once a day; when there is one, an **Update** button appears at the bottom of the panel. You can also use **Check for updates** in the gear menu, or turn the daily check off there. Nothing is installed until you click.

On the server, or on the Mac if you prefer the terminal, run this in the folder you cloned:

```bash
./update.sh
```

It downloads the newest release, checks its signature, lists the changes, tests or builds them and only then installs them. A release that is not signed with the key in `allowed_signers` is never installed, even if someone takes over the GitHub repository. If that fails, it goes back to the previous version. Your settings, key and data are never touched. Keep the cloned folder: updates run from it.

## Editing the panel

Press **Edit** at the bottom of the panel: move cards with the arrows, remove them with minus, bring them back with plus. The small tiles are ordered separately. **Default** restores the default layout.

In the Sleep tab of the trend chart, hover over a sleep stage to highlight it and see its duration.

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

Answer **"How are you feeling today?"** in the panel. If you have a Huawei watch, you can also enter Huawei Health's readiness score on the server:

```bash
python3 -I ~/health-panel-data/receiver.py feedback 2026-01-15 huawei 62
```

After 8 days of feedback the system fits the weights to your answers. The model is tested by predicting each day without having seen it, and is used only if it beats the starting weights by at least 7%. Each day is scored using only earlier answers, so past scores do not shift. Answering before you look at the score gives better results.

## Security

- Every request needs the key, and the server listens only on `127.0.0.1`. HTTPS comes from Caddy.
- The service runs in a sandbox: it sees only its own folder and the notes folder, cannot use `sudo` and cannot open connections to other machines.
- Records are checked before they are stored: only known fields with plausible values are kept, so text from a payload cannot reach the notes.
- The Mac app talks to the server only over HTTPS and does not follow redirects. For live heart rate it remembers the first watch it connects to; use **Forget this watch** in the gear menu to change it.
- If you use an `sslip.io` address and your server's IP will change, stop the phone and the Mac app first and create a new key afterwards. The next owner of that IP could otherwise receive your data. A domain of your own avoids this.
- If you turn on Caddy's access log, leave out the `x-api-key` header.
- To change the key: delete `~/health-panel-data/key`, run `./install.sh` on the server and enter the new key on the phone and the Mac.

## Troubleshooting

| Symptom | Check |
|---|---|
| The server returns 401 | Does `x-api-key` match `~/health-panel-data/key`? |
| The server returns 200 but nothing shows up | `python3 -I ~/health-panel-data/receiver.py sources`: is your app listed under "Rejected"? |
| Only steps arrive | Your app's sleep and heart rate permissions in Health Connect. Huawei: Health Sync's connection to Huawei Health; the first sync can take hours |
| Data does not arrive on its own | HC Webhook's background permission and battery restrictions |
| The panel says "Settings file missing" | Is `~/.config/health-panel/config.json` valid JSON? Fix it and reopen the app |
| No score | That day's sleep data has not arrived yet |

Server log: `journalctl -u health-panel -n 50`. To regenerate all notes: `python3 -I ~/health-panel-data/receiver.py rebuild`.

## Development

```bash
cd server && python3 -m unittest -v
```

```bash
cd mac && swift build && .build/debug/HealthPanel --onizleme demo panel.png
```

Keys, settings and databases are in `.gitignore`; do not add them to the repository.

## License

[GPL-3.0](LICENSE)
