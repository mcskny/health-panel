# Health Panel (Sağlık Paneli)

Akıllı saatinin verisini kendi sunucuna toplayan, ondan günlük **toparlanma, uyku ve yük** puanı çıkaran ve Mac menü çubuğunda gösteren küçük bir sistem. Puanlar kendi ortalamana göre hesaplanır; "Bugün nasılsın?" cevapların geldikçe ağırlıklar sana göre ayarlanır.

[English](README.md) · **Türkçe**

<img src="docs/panel.tr.png" width="392" alt="Menü çubuğu paneli, demo veriyle">

*Görüntüdeki veriler uydurmadır (uygulamanın demo modu).*

> Tıbbi ölçüm ya da tavsiye değildir. WHOOP ya da herhangi bir saat üreticisiyle bağı yoktur; formüller ve ağırlıklar bu projeye aittir.

## Nasıl çalışır

```
Saatin → telefondaki uygulaması → Health Connect → HC Webhook → senin sunucun → Mac paneli
              (Android telefon)                                score.py        + Markdown notlar
```

| Parça | Ne yapar |
|---|---|
| `server/receiver.py` | Telefondan gelen veriyi alır, SQLite'a yazar, günlük ve haftalık Markdown notu üretir |
| `server/score.py` | Puanları hesaplar ve geri bildirimden öğrenir |
| `mac/` | SwiftUI menü çubuğu uygulaması |

Sunucuda yalnız Python standart kütüphanesi kullanılır. Veri senin sunucunda kalır; Mac uygulaması ayrıca yalnız hava durumu için Open-Meteo'ya bağlanır, o da şehir yazarsan.

## Gerekenler

- Android 12+ telefon ve uygulaması Health Connect'e yazabilen bir saat ya da bileklik: Huawei, Honor, Xiaomi, Amazfit, Samsung, Pixel/Fitbit, Garmin, OnePlus ve diğerleri. **[Markan ne gönderiyor, nasıl bağlanır](docs/watches.tr.md)**
- [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) (açık kaynak); Huawei saatte ayrıca [Health Sync](https://healthsync.app) (ücretli, deneme süresi var)
- İnternetten erişilebilen, systemd kullanan bir Linux sunucu; Python 3.10+
- macOS 14+ ve Xcode ya da Command Line Tools (Swift 6)

Önce panele bakmak istersen: 4. adımda uygulamayı kurup dişli menüsünden **Demo data**'i aç. Sunucu gerekmez.

## Kurulum

### 1. Sunucuyu kur

Sunucuda:

```bash
git clone https://github.com/mcskny/health-panel.git
```

```bash
cd health-panel/server && ./install.sh
```

Betik dosyaları `~/health-panel-data` altına kopyalar, rastgele bir anahtar üretir ve `health-panel` servisini başlatır (servis için `sudo` ister). Denetle:

```bash
curl http://127.0.0.1:8787/health/status
```

`{"ok": true}` görmelisin. Sonra anahtarını oku; 3. ve 4. adımda gerekecek:

```bash
cat ~/health-panel-data/key
```

Notlar İngilizce üretilir; Türkçe istersen `~/health-panel-data/config.json` içinde `language` değerini `tr` yap. Kalkış saati (`wake_time`), yaş (`age`) ve saat dilimi (`timezone`) de oradadır. `raw_days`, ham paketlerin sorun giderme için kaç gün saklanacağını belirler (`0`: hiç, `null`: süresiz). Değişiklikten sonra `sudo systemctl restart health-panel` çalıştır. `vault` ya da `notes_path` değiştirirsen bunun yerine `./install.sh`'yi yeniden çalıştır; servis yalnız orada belirlenen klasörlere yazabilir.

### 2. HTTPS aç

Servis yalnız sunucunun içinden erişilir (`127.0.0.1`); dışarıya HTTPS ile açılmalı. [Caddy](https://caddyserver.com/docs/install) kur ve `/etc/caddy/Caddyfile` dosyasına ekle:

```
ALAN-ADIN {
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

Güvenlik duvarında 80 ve 443 portları açık olmalı. Alan adın yoksa [sslip.io](https://sslip.io) kullanabilirsin: IP'n `203.0.113.10` ise adres `203-0-113-10.sslip.io` olur. Başka bir cihazdan `https://ALAN-ADIN/health/status` adresini açıp `{"ok": true}` gördüğünü doğrula.

### 3. Telefonu bağla

1. **Saatinin uygulaması → Health Connect:** [Saat markasına göre kurulum](docs/watches.tr.md) sayfasında markanın bölümünü izle. Kısaca:

   | Saat | Yapılacak |
   |---|---|
   | Huawei | Health Sync'i kur; kaynak Huawei Health, hedef Health Connect |
   | Honor, Xiaomi, Amazfit, Samsung, Pixel/Fitbit, Garmin, OnePlus... | Saatin kendi uygulamasında Health Connect'i aç |

2. **`sources`:** Huawei dışındaki markalarda uygulamanın paket adını sunucudaki `~/health-panel-data/config.json` dosyasına yaz ve servisi yeniden başlat. Adlar marka sayfasında.
3. **HC Webhook:**
   - Adres: `https://ALAN-ADIN/health`
   - Başlık (header): `x-api-key`, değeri 1. adımdaki anahtar
   - Bütün veri türlerini seç, Health Connect izinlerini (arka plan izni dahil) ver
   - Adım, mesafe ve kaloride çözünürlüğü **Full** yap; yoksa saatlik adım grafiği boş kalır
   - Eşitleme aralığını 30 dakika yap
4. HC Webhook, saatinin uygulaması ve kullanıyorsan Health Sync için pil kısıtlamasını kapat.
5. Telefonun kendi sağlık uygulaması gibi ikinci bir uygulama da Health Connect'e yazıyorsa onun iznini kapat; adımlar iki kez sayılabilir.

HC Webhook'ta elle eşitle. Sunucuda `~/health-panel-data/vault/notes/health/` altında günün notu oluşmalı.

### 4. Mac uygulamasını kur

Mac'te:

```bash
git clone https://github.com/mcskny/health-panel.git
```

```bash
cd health-panel/mac && ./install.sh
```

İlk çalıştırma `~/.config/health-panel/config.json` dosyasını oluşturup durur. Dosyaya sunucu adresini (`https://ALAN-ADIN/health`) ve anahtarı yaz, sonra aynı komutu yeniden çalıştır. Uygulama derlenir, `~/Applications/Health Panel.app` olarak kurulur ve oturum açılışında başlar.

| Ayar | Açıklama |
|---|---|
| `server`, `key` | Zorunlu |
| `age` | Tahmini en yüksek nabız için |
| `city`, `latitude`, `longitude` | Hava satırı; silersen satır görünmez ve istek yapılmaz |
| `notesFolder` | İsteğe bağlı; notlar Mac'e eşitleniyorsa "Notu aç" düğmesi çıkar |

Uygulama İngilizce açılır; Türkçeyi dişli menüsündeki **Language / Dil** bölümünden seç.

## Güncelleme

GitHub'a girmene gerek yok. Uygulama günde bir kez yeni sürüm var mı diye bakar; varsa panelin altında **Güncelle** düğmesi çıkar. Dişli menüsünden elle de denetleyebilir, günlük denetimi kapatabilirsin. Sen basmadan hiçbir şey kurulmaz.

Sunucuda (ya da Mac'te terminalden) klonladığın klasörde:

```bash
./update.sh
```

En yeni sürümü indirir, imzasını denetler, değişiklikleri listeler, sınar ya da derler, ancak ondan sonra kurar. `allowed_signers` içindeki anahtarla imzalanmamış sürüm hiçbir zaman kurulmaz; GitHub reposu ele geçirilse bile. Olmazsa önceki sürüme döner. Ayarlarına, anahtarına ve verine dokunmaz. Klonladığın klasörü silme; güncelleme oradan çalışır.

## Paneli düzenle

Panelin altındaki **Düzenle**'ye bas: oklarla kapsülleri yukarı ya da aşağı taşı, eksiyle kaldır, artıyla geri getir. Karolar (adım, uyku, nabız...) ayrıca sıralanır. **Varsayılan** ilk düzene döndürür.

Eğilim grafiğinin Uyku sekmesinde fareyi bir evrenin üstüne getirince o evre parlar ve süresi yazılır.

## Puanlar

**Toparlanma (0–100)**, başlangıç ağırlıklarıyla:

| Bileşen | Ağırlık | Nasıl okunur |
|---|---|---|
| Gece HRV'si | 38 | Kendi ortalamana göre |
| Uyku süresi | 28 | O geceki ihtiyacına göre (8 saat + uyku borcu + yük payı) |
| Gece nabzı | 10 | Kendi ortalamana göre; az ölçüm gelen gecede etkisi düşer |
| Uyku kalitesi | 9 | Derin + REM süresi; uyanık geçen süre düşürür |
| Dünkü yük | 8 | Kendi olağan gününe göre |
| Gece bilek sıcaklığı | 7 | Yalnız olağanın üstüne çıkınca düşürür |

- **Kişisel taban:** son 30 gün, yakın geceler ağır basar. En az 4 gece gerekir; o zamana kadar puan uykuya dayanır.
- **Uyku (0–100):** süre 65, kalite 20, yatış düzeni 15.
- **Yük (0–21):** aktif kaloriden tahmin. Saat, nabzı bu zincirle seyrek aktardığı için nabızdan hesaplanmaz; saatte başlatılmayan ağırlık antrenmanı eksik görünür.

### Zamanla nasıl iyileşir

Paneldeki **"Bugün nasılsın?"** satırını işaretle. Huawei saatin varsa Huawei Health'in hazırlık puanını da sunucuda girebilirsin:

```bash
python3 -I ~/health-panel-data/receiver.py feedback 2026-01-15 huawei 62
```

8 günlük geri bildirimden sonra sistem, ağırlıkları senin cevaplarına uyduran bir model kurar. Model, her günü o günü görmeden tahmin ederek sınanır ve ancak başlangıç ağırlıklarından en az %7 iyiyse kullanılır. Her gün yalnız kendinden önceki cevaplarla puanlanır; geçmiş puanlar sonradan oynamaz. Cevabı puana bakmadan vermek daha iyi sonuç verir.

## Güvenlik

- Her istek anahtar ister ve sunucu yalnız `127.0.0.1` üzerinde dinler. HTTPS'i Caddy sağlar.
- Servis kapalı bir alanda çalışır: yalnız kendi klasörünü ve not klasörünü görür, `sudo` kullanamaz, başka makinelere bağlanamaz.
- Kayıtlar saklanmadan önce denetlenir: yalnız bilinen alanlar ve makul değerler kalır, paketteki metin notlara ulaşamaz.
- Mac uygulaması sunucuyla yalnız HTTPS üzerinden konuşur ve yönlendirmeleri izlemez. Canlı nabızda ilk bağlandığı saati hatırlar; değiştirmek için dişli menüsündeki **Saati unut**'u kullan.
- `sslip.io` adresi kullanıyorsan ve sunucunun IP'si değişecekse önce telefonu ve Mac uygulamasını durdur, sonra yeni anahtar üret. Yoksa o IP'nin yeni sahibi verini alabilir. Kendi alan adında bu sorun olmaz.
- Caddy'nin erişim günlüğünü açarsan `x-api-key` başlığını dışarıda bırak.
- Anahtarı değiştirmek için: `~/health-panel-data/key` dosyasını sil, sunucuda `./install.sh` çalıştır, yeni anahtarı telefona ve Mac'e yaz.

## Sorun giderme

| Belirti | Bak |
|---|---|
| Sunucu 401 dönüyor | `x-api-key` değeri `~/health-panel-data/key` ile aynı mı? |
| Hiç veri görünmüyor ama sunucu 200 dönüyor | `python3 -I ~/health-panel-data/receiver.py sources`: uygulaman "Rejected" altında mı? |
| Yalnız adım geliyor | Uygulamanın Health Connect'teki uyku ve nabız izinleri. Huawei'de Health Sync'in Huawei Health bağlantısı; ilk eşitleme saatler sürebilir |
| Veri kendiliğinden gelmiyor | HC Webhook'un arka plan izni ve pil kısıtlaması |
| Panel "Settings file missing" diyor | `~/.config/health-panel/config.json` geçerli JSON mu? Düzeltince uygulamayı yeniden aç |
| Puan yok | O günün uyku verisi henüz gelmemiştir |

Sunucu günlüğü: `journalctl -u health-panel -n 50`. Bütün notları yeniden üretmek için: `python3 -I ~/health-panel-data/receiver.py rebuild`.

## Geliştirme

```bash
cd server && python3 -m unittest -v
```

```bash
cd mac && swift build && .build/debug/HealthPanel --onizleme demo panel.png
```

Anahtar, ayar dosyası ve veritabanları `.gitignore` içindedir; bunları repoya ekleme.

## Lisans

[GPL-3.0](LICENSE)
