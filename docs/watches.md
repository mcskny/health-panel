# Setup by watch brand

[← README](../README.md) · **English** · [Türkçe](watches.tr.md)

The server does not care about the brand. It reads whatever your watch's app writes to Health Connect, Android's shared health store. So the setup is the same for every brand except for one step: getting the data into Health Connect.

| Brand | Bridge to Health Connect | `sources` value | Sleep | Heart rate | HRV |
|---|---|---|---|---|---|
| [Huawei](#huawei) ✅ | Huawei Health + Health Sync | `nl.appyhapps.healthsync` | Yes, with stages | Yes | Yes |
| [Honor](#honor) | Honor Health | `com.hihonor.health` | Not confirmed | Not confirmed | Not confirmed |
| [Xiaomi, Redmi](#xiaomi-redmi) | Mi Fitness | `com.xiaomi.wearable` | Yes, with stages | Partly | No |
| [Amazfit](#amazfit) | Zepp | `com.huami.watch.hmwatchmanager` | Yes, with stages | Yes | No |
| [Samsung Galaxy Watch](#samsung-galaxy-watch) | Samsung Health | `com.sec.android.app.shealth` | Yes | Yes | No |
| [Pixel Watch, Fitbit](#pixel-watch-fitbit) | Google Health | `com.fitbit.FitbitMobile` | Yes, with stages | Yes | Yes |
| [Garmin](#garmin) | Garmin Connect | `com.garmin.android.apps.connectmobile` | Yes | Yes | No |
| [OnePlus, OPPO](#oneplus-oppo) | OHealth | `com.heytap.health.international` | Yes | Yes | Not confirmed |
| [CMF by Nothing](#cmf-by-nothing) | Nothing X | `com.nothing.smartcenter` | Not confirmed | Not confirmed | Not confirmed |
| [Oura](#oura) | Oura | `com.ouraring.oura` | Yes | Yes | Yes |

✅ Tested with this project (Huawei Watch Fit 4 Pro). Everything else is compiled from help pages and reviews (December 2026) and may differ by model, region and app version. If you try one, please open an issue with the result.

## Steps for every brand

1. Do the brand's section below.
2. In Android **Settings**, search for **Health Connect**, open **App permissions**, choose your watch's app and allow everything it can write.
3. Set up the server, HTTPS and HC Webhook as described in the [README](../README.md#setup).
4. Run one manual sync in HC Webhook, then see which apps sent data:

   ```bash
   python3 -I ~/health-panel-data/receiver.py sources
   ```

5. Unless you use Health Sync, your app is listed under "Rejected". Copy its package name into `~/health-panel-data/config.json`:

   ```json
   "sources": ["com.xiaomi.wearable"]
   ```

6. Restart the service and sync again in HC Webhook. Rejected records are not stored, so they must be sent again:

   ```bash
   sudo systemctl restart health-panel
   ```

7. After one night, run the `sources` command again. For a recovery score you need at least `sleep` in the list; `heart_rate` and `heart_rate_variability` make it better.

Use a single app in `sources`. If two apps send the same steps, they are counted twice.

## Huawei

Huawei Health does not write to Health Connect itself, so a bridge is needed.

1. Pair the watch in **Huawei Health**; turn on sleep and heart rate tracking.
2. In **[Health Sync](https://healthsync.app)** (paid, with a trial) choose Huawei Health as the source and Health Connect as the destination. Enable sleep, heart rate, HRV, oxygen, temperature, steps, calories and workouts.
3. Leave `sources` at its default value.

The first sync can take hours.

## Honor

1. Pair the watch in **Honor Health** and turn on sleep and heart rate tracking.
2. Allow Honor Health to write in Health Connect (step 2 above).
3. Set `sources` to `com.hihonor.health`.

What we know: on an Honor phone, Honor Health did write steps, distance and calories to Health Connect. Whether sleep and heart rate from an Honor watch also arrive is not confirmed, and one integration vendor says the Android app does not share them. Check with the `sources` command after a night. If `sleep` is missing, there is no recovery score; try [Gadgetbridge](#gadgetbridge), which supports many Honor watches and bands.

If you use an Honor **phone** with another brand's watch, keep Honor Health out of `sources` and revoke its write permission in Health Connect, so the phone's steps are not added to the watch's.

## Xiaomi, Redmi

1. Pair the watch or band in **Mi Fitness**.
2. In Mi Fitness open **Profile → Settings** and turn on **Health Connect** (in some versions it is under **Accounts → Add accounts**).
3. Set `sources` to `com.xiaomi.wearable`.

Google lists sleep with stages, workouts and calories as shared, but not HRV, oxygen, skin temperature or heart rate outside workouts. So recovery rests mostly on sleep, and the night heart rate component may stay empty. If the night's sleep does not show up, open Mi Fitness in the morning so the band can sync.

Older bands paired with **Zepp Life** use a different app (`com.xiaomi.hm.health`); its Health Connect support is not confirmed.

## Amazfit

1. Pair the watch in **Zepp**.
2. Open **Profile → 3rd-party account linking → Health Connect** (in some versions **Profile → App settings**) and allow all data types.
3. Set `sources` to `com.huami.watch.hmwatchmanager`.

Google lists sleep with stages, heart rate, resting heart rate and oxygen as shared, but not HRV or skin temperature.

## Samsung Galaxy Watch

1. In **Samsung Health** open **Settings → Health Connect → App permissions → Samsung Health** and allow everything.
2. Run **Settings → Sync with Samsung account → Sync now** once.
3. Set `sources` to `com.sec.android.app.shealth`.

According to Google, HRV, resting heart rate and skin temperature are not shared.

## Pixel Watch, Fitbit

1. In **Google Health** (formerly Fitbit) open **Connections → Partner apps → Manage Health Connect** and allow it to write.
2. Set `sources` to `com.fitbit.FitbitMobile`.

Sleep with stages, heart rate and HRV can be written, so most of the score works. Skin temperature may arrive as a difference from your baseline; that form is not scored yet.

## Garmin

1. In **Garmin Connect** turn on Health Connect sharing; the menu is described on Garmin's support pages.
2. Set `sources` to `com.garmin.android.apps.connectmobile`.

Sleep, heart rate, steps and calories are shared. HRV status and Body Battery are not.

## OnePlus, OPPO

1. In **OHealth** open **Profile → Health Connect → Connect** and allow sleep, heart rate, calories and workouts.
2. Set `sources` to `com.heytap.health.international`.

If only steps arrive, sleep and heart rate usually need to be allowed separately in Health Connect.

## CMF by Nothing

1. Pair the watch in **Nothing X**, which replaced the CMF Watch app in 2026.
2. Allow Nothing X to write in Health Connect, if it is listed there.
3. Set `sources` to the package name shown by the `sources` command (probably `com.nothing.smartcenter`).

Health Connect sync was announced for the Watch Pro 2 in 2024 with the old app. Which types Nothing X writes today is not confirmed.

## Oura

1. In **Oura** open **Settings → Data Sharing → Health Connect** and turn on the types you want.
2. Set `sources` to `com.ouraring.oura`.

Sleep, heart rate and HRV are exported.

## Gadgetbridge

[Gadgetbridge](https://gadgetbridge.org/gadgets/) is a free, open-source app that replaces the vendor's app. It supports many Xiaomi, Redmi, Amazfit, Honor, Huawei and CMF devices and can write sleep, heart rate, HRV and temperature to Health Connect when the watch records them.

1. Check your model on their list. Some models need a pairing key that you first get through the vendor's app.
2. Pair the watch, then turn on **Settings → External Integrations → Health Connect** and select the device.
3. Set `sources` to the package name shown by the `sources` command.

You usually cannot use it together with the vendor's app, and some of the watch's own features stop working.

## Another brand

If the app appears under **Settings → Health Connect → App permissions**, follow the steps for every brand above. If it does not, see whether [Health Sync](https://healthsync.app) can read it.

**Apple Watch:** not tested. HC Webhook has an iPhone version, but whether its data works with this server is unknown.

## How missing data affects the score

A missing component is dropped and the remaining weights are redistributed; the score still runs from 0 to 100.

| Missing | Result |
|---|---|
| HRV | Recovery relies mostly on sleep and says less about the state of your body |
| Heart rate during sleep | The night heart rate component is dropped |
| Sleep stages | Sleep quality is not computed |
| Night temperature | That component is dropped. Only absolute degrees, as sent by Health Sync, are read for now |
| Both sleep and HRV | No recovery score; steps and strain still work |

Choose the **Full** resolution for heart rate and HRV in HC Webhook; night values are computed from individual samples. "How are you feeling today?" works with every brand and is enough for learning.

## Sources

- Google Health: [what devices share](https://support.google.com/googlehealth/answer/14236613?hl=en) (Xiaomi, Amazfit, Samsung, Garmin, Oura; it describes what reaches Google Health, so Health Connect itself may differ), [Health Connect permissions](https://support.google.com/googlehealth/answer/14506680?hl=en)
- Honor: package data received by this project; [Sahha](https://sahha.ai/integrations/honor-health/) for the opposite claim
- Xiaomi: [FitMesh](https://www.fitmesh.fit/en/blog/xiaomi-amazfit-health-connect-data-dashboard), [WeMove](https://www.reaction-club.com/guides/xiaomi-health-connect)
- Amazfit: [Gadgets & Wearables](https://gadgetsandwearables.com/2025/01/24/zepp-health-connect/), [Notebookcheck](https://www.notebookcheck.net/Amazfit-smartwatches-get-new-Health-Connect-data-sync-feature.951489.0.html)
- [Samsung Health Connect FAQ](https://developer.samsung.com/health/health-connect-faq.html)
- [What Garmin shares, Android Central](https://www.androidcentral.com/wearables/garmin/heres-everything-garmin-will-and-wont-share-with-google-health-connect)
- OnePlus: [FitMesh](https://www.fitmesh.fit/en/sync/oneplus-health)
- CMF: [GSMArena](https://www.gsmarena.com/cmf_watch_pro_2_update_adds_google_health_connect_syncing-news-64042.php), [Android Authority](https://www.androidauthority.com/cmf-watch-app-to-nothing-x-app-3654596)
- [Oura and Health Connect](https://support.ouraring.com/hc/en-us/articles/10786105824531)
- [Gadgetbridge and Health Connect](https://gadgetbridge.org/basics/integrations/health-connect/)
