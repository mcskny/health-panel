# Sağlık Paneli

Huawei saatinin verisini kendi sunucuna toplayan, ondan günlük **toparlanma, uyku ve yük** puanı çıkaran ve Mac menü çubuğunda gösteren küçük bir sistem. Puanlar kendi ortalamana göre hesaplanır; "Bugün nasılsın?" cevapların geldikçe ağırlıklar sana göre ayarlanır.

**Türkçe** · [English](README.en.md)

<img src="docs/panel.png" width="392" alt="Menü çubuğu paneli, demo veriyle">

*Görüntüdeki veriler uydurmadır (uygulamanın demo modu).*

> Tıbbi ölçüm ya da tavsiye değildir. Huawei veya WHOOP ile bir bağı yoktur; formüller ve ağırlıklar bu projeye aittir.

## Nasıl çalışır

```
Huawei saat → Huawei Health → Health Sync → Health Connect → HC Webhook → senin sunucun → Mac paneli
                        (Android telefon)                                  puan.py       + Markdown notlar
```

| Parça | Ne yapar |
|---|---|
| `sunucu/alici.py` | Telefondan gelen veriyi alır, SQLite'a yazar, günlük ve haftalık Markdown notu üretir |
| `sunucu/puan.py` | Puanları hesaplar ve geri bildirimden öğrenir |
| `mac/` | SwiftUI menü çubuğu uygulaması |

Sunucuda yalnız Python standart kütüphanesi kullanılır. Veri senin sunucunda kalır; Mac uygulaması ayrıca yalnız hava durumu için Open-Meteo'ya bağlanır, o da şehir yazarsan.

## Gerekenler

- Android 12+ telefon ve Huawei saat (Huawei Watch Fit 4 Pro ile denendi). Başka marka mı? → [Diğer saatleri bağlama](docs/saatler.md)
- [Health Sync](https://healthsync.app) (ücretli, deneme süresi var) ve [HC Webhook](https://github.com/mcnaveen/health-connect-webhook) (açık kaynak)
- İnternetten erişilebilen, systemd kullanan bir Linux sunucu; Python 3.10+
- macOS 14+ ve Xcode ya da Command Line Tools (Swift 6)

Önce panele bakmak istersen: 4. adımda uygulamayı kurup dişli menüsünden **Demo veriler**'i aç. Sunucu gerekmez.

## Kurulum

### 1. Sunucuyu kur

Sunucuda:

```bash
git clone https://github.com/mcskny/saglik-paneli.git
```

```bash
cd saglik-paneli/sunucu && ./kur.sh
```

Betik dosyaları `~/saglik` altına kopyalar, rastgele bir anahtar üretir ve `saglik-alici` servisini başlatır (servis için `sudo` ister). Denetle:

```bash
curl http://127.0.0.1:8787/saglik/durum
```

`{"ok": true}` görmelisin. Sonra anahtarını oku; 3. ve 4. adımda gerekecek:

```bash
cat ~/saglik/anahtar
```

İstersen `~/saglik/ayar.json` içinde kalkış saatini, yaşını ve saat dilimini değiştir, ardından `sudo systemctl restart saglik-alici` çalıştır.

### 2. HTTPS aç

Servis yalnız sunucunun içinden erişilir (`127.0.0.1`); dışarıya HTTPS ile açılmalı. [Caddy](https://caddyserver.com/docs/install) kur ve `/etc/caddy/Caddyfile` dosyasına ekle:

```
ALAN-ADIN {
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

Güvenlik duvarında 80 ve 443 portları açık olmalı. Alan adın yoksa [sslip.io](https://sslip.io) kullanabilirsin: IP'n `203.0.113.10` ise adres `203-0-113-10.sslip.io` olur. Başka bir cihazdan `https://ALAN-ADIN/saglik/durum` adresini açıp `{"ok": true}` gördüğünü doğrula.

### 3. Telefonu bağla

1. **Huawei Health:** saati eşle, uyku ve nabız takibini aç.
2. **Health Sync:** kaynak olarak Huawei Health'i, hedef olarak Health Connect'i seç; uyku, nabız, HRV, oksijen, sıcaklık, adım, kalori ve antrenmanı aç.
3. **HC Webhook:**
   - Adres: `https://ALAN-ADIN/saglik`
   - Başlık (header): `x-api-key`, değeri 1. adımdaki anahtar
   - Bütün veri türlerini seç, Health Connect izinlerini (arka plan izni dahil) ver
   - Adım, mesafe ve kaloride çözünürlüğü **Full** yap; yoksa saatlik adım grafiği boş kalır
   - Eşitleme aralığını 30 dakika yap
4. Health Sync ve HC Webhook için pil kısıtlamasını kapat.
5. Telefonun kendi sağlık uygulaması Health Connect'e yazıyorsa o izni kapat; adımlar iki kez sayılabilir.

HC Webhook'ta elle eşitle. Sunucuda `~/saglik/kasa/notes/saglik/` altında günün notu oluşmalı.

### 4. Mac uygulamasını kur

Mac'te:

```bash
git clone https://github.com/mcskny/saglik-paneli.git
```

```bash
cd saglik-paneli/mac && ./kur.sh
```

İlk çalıştırma `~/.config/saglik-paneli/ayar.json` dosyasını oluşturup durur. Dosyaya sunucu adresini (`https://ALAN-ADIN/saglik`) ve anahtarı yaz, sonra aynı komutu yeniden çalıştır. Uygulama derlenir, `~/Applications/Sağlık.app` olarak kurulur ve oturum açılışında başlar.

| Ayar | Açıklama |
|---|---|
| `sunucu`, `anahtar` | Zorunlu |
| `yas` | Tahmini en yüksek nabız için |
| `sehir`, `enlem`, `boylam` | Hava satırı; silersen satır görünmez ve istek yapılmaz |
| `notKlasoru` | İsteğe bağlı; notlar Mac'e eşitleniyorsa "Notu aç" düğmesi çıkar |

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

Paneldeki **"Bugün nasılsın?"** satırını işaretle. İstersen Huawei Health'in hazırlık puanını da sunucuda girebilirsin:

```bash
python3 -I ~/saglik/alici.py geri 2026-01-15 huawei 62
```

8 günlük geri bildirimden sonra sistem, ağırlıkları senin cevaplarına uyduran bir model kurar. Model, her günü o günü görmeden tahmin ederek sınanır ve ancak başlangıç ağırlıklarından en az %7 iyiyse kullanılır. Her gün yalnız kendinden önceki cevaplarla puanlanır; geçmiş puanlar sonradan oynamaz. Cevabı puana bakmadan vermek daha iyi sonuç verir.

## Sorun giderme

| Belirti | Bak |
|---|---|
| Sunucu 401 dönüyor | `x-api-key` değeri `~/saglik/anahtar` ile aynı mı? |
| Hiç veri görünmüyor ama sunucu 200 dönüyor | `python3 -I ~/saglik/alici.py kaynaklar`: uygulaman "Elenen" altında mı? |
| Yalnız adım geliyor | Health Sync'in Huawei Health bağlantısı; ilk eşitleme saatler sürebilir |
| Veri kendiliğinden gelmiyor | HC Webhook'un arka plan izni ve pil kısıtlaması |
| Panel "Ayar dosyası eksik" diyor | `~/.config/saglik-paneli/ayar.json` geçerli JSON mu? Düzeltince uygulamayı yeniden aç |
| Puan yok | O günün uyku verisi henüz gelmemiştir |

Sunucu günlüğü: `journalctl -u saglik-alici -n 50`. Bütün notları yeniden üretmek için: `python3 -I ~/saglik/alici.py yeniden`.

## Geliştirme

```bash
cd sunucu && python3 -m unittest -v
```

```bash
cd mac && swift build && .build/debug/SaglikMenu --onizleme demo panel.png
```

Anahtar, ayar dosyası ve veritabanları `.gitignore` içindedir; bunları repoya ekleme.

## Lisans

[GPL-3.0](LICENSE)
