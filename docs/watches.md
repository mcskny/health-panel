# Connecting other watches

[← README](../README.md) · **English** · [Türkçe](watches.tr.md)

The server does not care about the brand; it reads what is written to Health Connect. If your watch's app writes there, this system can work.

> Tested only with the Huawei Watch Fit 4 Pro + Health Sync. The table below is compiled from vendor and Google help pages (December 2026). If you try your own watch, please open an issue with the result.

## Steps

1. Turn on Health Connect sharing in your watch's app (see the table).
2. Follow the server, HTTPS and HC Webhook steps in the README. Non-Huawei watches usually do not need Health Sync.
3. Run one manual sync in HC Webhook, then list the apps that sent data:

   ```bash
   python3 -I ~/health-panel-data/receiver.py sources
   ```

4. Your app appears under "Rejected". Add its package name to `sources` in `~/health-panel-data/config.json`:

   ```json
   "sources": ["com.ouraring.oura"]
   ```

5. Restart the service and sync again in HC Webhook. Rejected records are not stored, so they must be sent again:

   ```bash
   sudo systemctl restart health-panel
   ```

List a single app. If two apps send the same steps, they are counted twice.

## What each watch sends

| Watch | App and package name | Sleep | Heart rate | HRV | Where to enable |
|---|---|---|---|---|---|
| Huawei | Health Sync · `nl.appyhapps.healthsync` | Yes, with stages | Yes | Yes | Health Sync, destination: Health Connect |
| Oura | Oura · `com.ouraring.oura` | Yes | Yes | Yes | Settings → Data Sharing → Health Connect |
| Fitbit, Pixel Watch | Google Health · `com.fitbit.FitbitMobile` | Yes, with stages | Yes | Yes | Connections → Partner apps → Manage Health Connect |
| Samsung Galaxy Watch | Samsung Health · `com.sec.android.app.shealth` | Yes | Yes | Not shared, per Google | Settings → Health Connect → App permissions |
| Garmin | Garmin Connect · `com.garmin.android.apps.connectmobile` | Yes | Yes | Not shared, per Google | See Garmin's support page |
| Xiaomi | Mi Fitness · `com.xiaomi.wearable` | Not clear from the docs | Yes | Not shared, per Google | The app's settings |
| Amazfit | Zepp · `com.huami.watch.hmwatchmanager` | Not clear from the docs | Not clear from the docs | Not shared, per Google | The app's settings |
| Gadgetbridge devices | The command in step 3 shows the package name | Yes | Yes | If the watch records it | Settings → External Integrations → Health Connect |

[Health Sync](https://healthsync.app) can also bring other brands' apps into Health Connect; try it if your watch's own app is not enough.

**Apple Watch:** no route from Apple Health was tested here. HC Webhook has an iPhone version, but whether its data works with this server is unknown.

## How missing data affects the score

A missing component is dropped and the remaining weights are redistributed; the score still runs from 0 to 100.

| Missing | Result |
|---|---|
| HRV | Recovery relies mostly on sleep and says less about the state of your body |
| Sleep stages | Sleep quality is not computed |
| Night temperature | That component is dropped. For now only absolute degrees, as sent by Health Sync, are read; skin temperature sent as a difference from baseline is not scored |
| Both sleep and HRV | No recovery score |

Choose the **Full** resolution for heart rate and HRV in HC Webhook; night values are computed from individual samples. The Huawei score is only optional feedback; with other watches "How are you feeling today?" is enough.

## Sources

- Google Health: [Health Connect permissions](https://support.google.com/googlehealth/answer/14506680?hl=en), [what devices share](https://support.google.com/googlehealth/answer/14236613?hl=en). The second page describes what reaches Google Health; Health Connect itself may differ.
- [Samsung Health Connect FAQ](https://developer.samsung.com/health/health-connect-faq.html)
- [Oura and Health Connect](https://support.ouraring.com/hc/en-us/articles/10786105824531)
- [What Garmin shares, Android Central](https://www.androidcentral.com/wearables/garmin/heres-everything-garmin-will-and-wont-share-with-google-health-connect)
- [Gadgetbridge and Health Connect](https://gadgetbridge.org/basics/integrations/health-connect/)
