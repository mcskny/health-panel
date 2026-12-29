# Saat markasına göre kurulum

[← README](../README.tr.md) · [English](watches.md) · **Türkçe**

Sunucu için saatin markası önemli değil. Saatinin uygulaması Health Connect'e (Android'in ortak sağlık deposu) ne yazarsa onu okur. Bu yüzden kurulum her markada aynıdır; değişen tek adım, verinin Health Connect'e ulaşmasıdır.

| Marka | Health Connect'e köprü | `sources` değeri | Uyku | Nabız | HRV |
|---|---|---|---|---|---|
| [Huawei](#huawei) ✅ | Huawei Health + Health Sync | `nl.appyhapps.healthsync` | Var, evreli | Var | Var |
| [Honor](#honor) | Honor Sağlık | `com.hihonor.health` | Doğrulanmadı | Doğrulanmadı | Doğrulanmadı |
| [Xiaomi, Redmi](#xiaomi-redmi) | Mi Fitness | `com.xiaomi.wearable` | Var, evreli | Kısmen | Yok |
| [Amazfit](#amazfit) | Zepp | `com.huami.watch.hmwatchmanager` | Var, evreli | Var | Yok |
| [Samsung Galaxy Watch](#samsung-galaxy-watch) | Samsung Health | `com.sec.android.app.shealth` | Var | Var | Yok |
| [Pixel Watch, Fitbit](#pixel-watch-fitbit) | Google Health | `com.fitbit.FitbitMobile` | Var, evreli | Var | Var |
| [Garmin](#garmin) | Garmin Connect | `com.garmin.android.apps.connectmobile` | Var | Var | Yok |
| [OnePlus, OPPO](#oneplus-oppo) | OHealth | `com.heytap.health.international` | Var | Var | Doğrulanmadı |
| [CMF (Nothing)](#cmf-nothing) | Nothing X | `com.nothing.smartcenter` | Doğrulanmadı | Doğrulanmadı | Doğrulanmadı |
| [Oura](#oura) | Oura | `com.ouraring.oura` | Var | Var | Var |

✅ Bu projeyle denendi (Huawei Watch Fit 4 Pro). Diğerleri yardım sayfaları ve incelemelerden derlendi (Aralık 2026); modele, bölgeye ve uygulama sürümüne göre değişebilir. Denersen sonucu bir issue ile yaz.

## Her marka için adımlar

1. Aşağıda markanın bölümünü yap.
2. Android **Ayarlar**'da **Health Connect**'i ara, **Uygulama izinleri**'ni aç, saatinin uygulamasını seç ve yazabildiği her şeye izin ver.
3. Sunucuyu, HTTPS'i ve HC Webhook'u [README](../README.tr.md#kurulum)'deki gibi kur.
4. HC Webhook'ta bir kez elle eşitle, sonra hangi uygulamalardan veri geldiğine bak:

   ```bash
   python3 -I ~/health-panel-data/receiver.py sources
   ```

5. Health Sync kullanmıyorsan uygulaman "Rejected" altında görünür. Paket adını `~/health-panel-data/config.json` dosyasına yaz:

   ```json
   "sources": ["com.xiaomi.wearable"]
   ```

6. Servisi yeniden başlat ve HC Webhook'ta yeniden eşitle. Elenen kayıtlar saklanmaz, yeniden gönderilmeleri gerekir:

   ```bash
   sudo systemctl restart health-panel
   ```

7. Bir gece sonra `sources` komutunu yeniden çalıştır. Toparlanma puanı için listede en az `sleep` olmalı; `heart_rate` ve `heart_rate_variability` puanı iyileştirir.

`sources` içine tek uygulama yaz. Aynı adımı iki uygulama gönderirse iki kez sayılır.

## Huawei

Huawei Health, Health Connect'e kendisi yazmaz; köprü gerekir.

1. Saati **Huawei Health** ile eşle; uyku ve nabız takibini aç.
2. **[Health Sync](https://healthsync.app)**'te (ücretli, deneme süresi var) kaynak olarak Huawei Health'i, hedef olarak Health Connect'i seç. Uyku, nabız, HRV, oksijen, sıcaklık, adım, kalori ve antrenmanı aç.
3. `sources` değerini olduğu gibi bırak.

İlk eşitleme saatler sürebilir.

## Honor

1. Saati **Honor Sağlık** ile eşle; uyku ve nabız takibini aç.
2. Health Connect'te Honor Sağlık'a yazma izni ver (yukarıdaki 2. adım).
3. `sources` değerini `com.hihonor.health` yap.

Bildiklerimiz: Bir Honor telefonda Honor Sağlık, Health Connect'e adım, mesafe ve kalori yazdı. Honor saatin uykusunun ve nabzının da gelip gelmediği doğrulanmadı; bir entegrasyon şirketi Android uygulamasının bunları paylaşmadığını söylüyor. Bir gece sonra `sources` komutuyla bak. `sleep` yoksa toparlanma puanı çıkmaz; birçok Honor saati ve bilekliği destekleyen [Gadgetbridge](#gadgetbridge)'i dene.

Honor **telefonu** başka marka saatle kullanıyorsan Honor Sağlık'ı `sources`'a yazma ve Health Connect'teki yazma iznini kaldır; yoksa telefonun adımları saatinkine eklenebilir.

## Xiaomi, Redmi

1. Saati ya da bilekliği **Mi Fitness** ile eşle.
2. Mi Fitness'ta **Profil → Ayarlar** içinde **Health Connect**'i aç (bazı sürümlerde **Hesaplar → Hesap ekle** altında).
3. `sources` değerini `com.xiaomi.wearable` yap.

Google'a göre evreleriyle uyku, antrenman ve kalori paylaşılıyor; HRV, oksijen, cilt sıcaklığı ve antrenman dışı nabız paylaşılmıyor. Bu yüzden toparlanma çoğunlukla uykuya dayanır, gece nabzı boş kalabilir. Gecenin uykusu görünmüyorsa sabah Mi Fitness'ı aç ki bileklik eşitlensin.

**Zepp Life** ile eşlenen eski bileklikler başka bir uygulama kullanır (`com.xiaomi.hm.health`); onun Health Connect desteği doğrulanmadı.

## Amazfit

1. Saati **Zepp** ile eşle.
2. **Profil → Üçüncü taraf hesap bağlama → Health Connect**'i aç (bazı sürümlerde **Profil → Uygulama ayarları**) ve bütün veri türlerine izin ver.
3. `sources` değerini `com.huami.watch.hmwatchmanager` yap.

Google'a göre evreleriyle uyku, nabız, dinlenme nabzı ve oksijen paylaşılıyor; HRV ve cilt sıcaklığı paylaşılmıyor.

## Samsung Galaxy Watch

1. **Samsung Health**'te **Ayarlar → Health Connect → Uygulama izinleri → Samsung Health**'i aç, hepsine izin ver.
2. Bir kez **Ayarlar → Samsung hesabı ile senkronize et → Şimdi senkronize et** yap.
3. `sources` değerini `com.sec.android.app.shealth` yap.

Google'a göre HRV, dinlenme nabzı ve cilt sıcaklığı paylaşılmıyor.

## Pixel Watch, Fitbit

1. **Google Health**'te (eski adı Fitbit) **Bağlantılar → İş ortağı uygulamaları → Health Connect'i yönet**'i aç, yazma izni ver.
2. `sources` değerini `com.fitbit.FitbitMobile` yap.

Evreleriyle uyku, nabız ve HRV yazılabildiği için puanın çoğu çalışır. Cilt sıcaklığı taban farkı olarak gelebilir; o biçim henüz puana girmiyor.

## Garmin

1. **Garmin Connect**'te Health Connect paylaşımını aç; menünün yeri Garmin'in destek sayfalarında anlatılıyor.
2. `sources` değerini `com.garmin.android.apps.connectmobile` yap.

Uyku, nabız, adım ve kalori paylaşılıyor. HRV durumu ve Body Battery paylaşılmıyor.

## OnePlus, OPPO

1. **OHealth**'te **Profil → Health Connect → Bağlan**'ı aç; uyku, nabız, kalori ve antrenmana izin ver.
2. `sources` değerini `com.heytap.health.international` yap.

Yalnız adım geliyorsa uyku ve nabza çoğu zaman Health Connect içinden ayrıca izin vermek gerekir.

## CMF (Nothing)

1. Saati, 2026'da CMF Watch uygulamasının yerini alan **Nothing X** ile eşle.
2. Health Connect'te görünüyorsa Nothing X'e yazma izni ver.
3. `sources` değerini `sources` komutunun gösterdiği paket adı yap (büyük olasılıkla `com.nothing.smartcenter`).

Health Connect eşitlemesi 2024'te Watch Pro 2 için eski uygulamayla duyurulmuştu. Nothing X'in bugün hangi türleri yazdığı doğrulanmadı.

## Oura

1. **Oura**'da **Settings → Data Sharing → Health Connect**'i aç, istediğin türleri seç.
2. `sources` değerini `com.ouraring.oura` yap.

Uyku, nabız ve HRV aktarılıyor.

## Gadgetbridge

[Gadgetbridge](https://gadgetbridge.org/gadgets/), üreticinin uygulamasının yerine geçen ücretsiz ve açık kaynak bir uygulama. Birçok Xiaomi, Redmi, Amazfit, Honor, Huawei ve CMF cihazını destekler; saat ölçüyorsa uyku, nabız, HRV ve sıcaklığı Health Connect'e yazabilir.

1. Modelini listelerinde ara. Bazı modeller, önce üreticinin uygulamasından alınan bir eşleme anahtarı ister.
2. Saati eşle, sonra **Settings → External Integrations → Health Connect**'i açıp cihazı seç.
3. `sources` değerini `sources` komutunun gösterdiği paket adı yap.

Genellikle üreticinin uygulamasıyla birlikte kullanılamaz ve saatin bazı özellikleri çalışmaz.

## Başka bir marka

Uygulama **Ayarlar → Health Connect → Uygulama izinleri** altında görünüyorsa yukarıdaki ortak adımları izle. Görünmüyorsa [Health Sync](https://healthsync.app) onu okuyabiliyor mu diye bak.

**Apple Watch:** denenmedi. HC Webhook'un iPhone sürümü var, ama gönderdiği verinin bu sunucuyla uyumu bilinmiyor.

## Eksik veri puanı nasıl etkiler

Gelmeyen bileşen hesaptan çıkar, kalanların ağırlığı yeniden paylaştırılır; puan yine 0–100 arasındadır.

| Eksik | Sonuç |
|---|---|
| HRV | Toparlanma çoğunlukla uykuya dayanır, vücudunun durumunu daha az yansıtır |
| Uykudaki nabız | Gece nabzı bileşeni çıkar |
| Uyku evreleri | Uyku kalitesi hesaplanmaz |
| Gece sıcaklığı | O bileşen çıkar. Şimdilik yalnız Health Sync'in gönderdiği gibi mutlak derece okunur |
| Uyku ve HRV birlikte | Toparlanma puanı çıkmaz; adım ve yük çalışır |

Nabız ve HRV için HC Webhook'ta **Full** çözünürlüğü seç; gece değerleri tek tek ölçümlerden hesaplanır. "How are you feeling today?" sorusu her markada çalışır ve öğrenme için yeterlidir.

## Kaynaklar

Kaynakların tam listesi [İngilizce sayfanın](watches.md#sources) sonunda.
