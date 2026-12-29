# Diğer saatleri bağlama

[← README](../README.tr.md) · [English](watches.md) · **Türkçe**

Sunucu, saatin markasını değil Health Connect'e yazılan veriyi bilir. Saatinin uygulaması Health Connect'e yazıyorsa bu sistem çalışabilir.

> Yalnız Huawei Watch Fit 4 Pro + Health Sync ile denendi. Aşağıdaki tablo üreticilerin ve Google'ın yardım sayfalarından derlendi (Aralık 2026); kendi saatinde denersen sonucu bir issue ile yaz.

## Adımlar

1. Saatinin uygulamasında Health Connect paylaşımını aç (yerleri tabloda).
2. README'deki sunucu, HTTPS ve HC Webhook adımlarını aynen yap. Huawei dışındaki saatlerde Health Sync çoğu zaman gerekmez.
3. HC Webhook'ta bir kez elle eşitle, sonra sunucuda gelen uygulamaları listele:

   ```bash
   python3 -I ~/health-panel-data/receiver.py sources
   ```

4. Uygulaman "Rejected" altında görünür. Paket adını `~/health-panel-data/config.json` içindeki `sources` listesine yaz:

   ```json
   "sources": ["com.ouraring.oura"]
   ```

5. Servisi yeniden başlat ve HC Webhook'ta yeniden eşitle. Önceden elenen kayıtlar saklanmaz, yeniden gönderilmeleri gerekir:

   ```bash
   sudo systemctl restart health-panel
   ```

Listeye tek uygulama yaz. Aynı adımı iki uygulama gönderirse iki kez sayılır.

## Hangi saat ne gönderiyor

| Saat | Uygulama ve paket adı | Uyku | Nabız | HRV | Nereden açılır |
|---|---|---|---|---|---|
| Huawei | Health Sync · `nl.appyhapps.healthsync` | Var, evreli | Var | Var | Health Sync'te hedef: Health Connect |
| Oura | Oura · `com.ouraring.oura` | Var | Var | Var | Settings → Data Sharing → Health Connect |
| Fitbit, Pixel Watch | Google Health · `com.fitbit.FitbitMobile` | Var, evreli | Var | Var | Connections → Partner apps → Manage Health Connect |
| Samsung Galaxy Watch | Samsung Health · `com.sec.android.app.shealth` | Var | Var | Google'a göre paylaşılmıyor | Settings → Health Connect → App permissions |
| Garmin | Garmin Connect · `com.garmin.android.apps.connectmobile` | Var | Var | Google'a göre paylaşılmıyor | Garmin'in yardım sayfasına bak |
| Xiaomi | Mi Fitness · `com.xiaomi.wearable` | Belgelerde net değil | Var | Google'a göre paylaşılmıyor | Uygulamanın ayarları |
| Amazfit | Zepp · `com.huami.watch.hmwatchmanager` | Belgelerde net değil | Belgelerde net değil | Google'a göre paylaşılmıyor | Uygulamanın ayarları |
| Gadgetbridge destekli saatler | Paket adını 3. adımdaki komut gösterir | Var | Var | Saat ölçüyorsa | Settings → External Integrations → Health Connect |

[Health Sync](https://healthsync.app) başka markaların uygulamalarını da Health Connect'e taşıyabilir; saatinin kendi uygulaması yetmezse onu dene.

**Apple Watch:** Apple Health'i Health Connect'e taşıyan bir yol burada denenmedi. HC Webhook'un iPhone sürümü var, ama gönderdiği verinin bu sunucuyla uyumu bilinmiyor.

## Eksik veri puanı nasıl etkiler

Gelmeyen bileşen hesaptan çıkar, kalanların ağırlığı yeniden paylaştırılır; puan yine 0–100 arasındadır.

| Eksik | Sonuç |
|---|---|
| HRV | Toparlanma çoğunlukla uykuya dayanır, vücudunun durumunu daha az yansıtır |
| Uyku evreleri | Uyku kalitesi hesaplanmaz |
| Gece sıcaklığı | O bileşen çıkar. Şimdilik yalnız Health Sync'in gönderdiği gibi mutlak derece okunur; taban farkı olarak gelen cilt sıcaklığı puana girmez |
| Uyku ve HRV birlikte | Toparlanma puanı çıkmaz |

Nabız ve HRV için HC Webhook'ta **Full** çözünürlüğü seç; gece değerleri tek tek ölçümlerden hesaplanır. Huawei puanı yalnız isteğe bağlı bir geri bildirimdir, başka saatlerde "Bugün nasılsın?" yeterlidir.

## Kaynaklar

- Google Health: [Health Connect izinleri](https://support.google.com/googlehealth/answer/14506680?hl=en), [cihazların paylaştıkları](https://support.google.com/googlehealth/answer/14236613?hl=en). İkincisi Google Health'e ulaşan veriyi anlatır; Health Connect'te durum farklı olabilir.
- [Samsung Health Connect SSS](https://developer.samsung.com/health/health-connect-faq.html)
- [Oura ve Health Connect](https://support.ouraring.com/hc/en-us/articles/10786105824531)
- [Garmin'in paylaştıkları, Android Central](https://www.androidcentral.com/wearables/garmin/heres-everything-garmin-will-and-wont-share-with-google-health-connect)
- [Gadgetbridge ve Health Connect](https://gadgetbridge.org/basics/integrations/health-connect/)
