import AppKit
import CoreGraphics
import SwiftUI

// Günlük verilerden ve canlı nabızdan kural tabanlı öneriler üretir.
// Her önerinin dayandığı sayılar (veri) ve kısa bir gerekçesi (neden) var.
// Genel sağlık bilgisidir; teşhis koymaz, tıbbi tavsiye değildir.

struct Oneri: Identifiable {
    enum Tur { case iyi, bilgi, dikkat, uyari }

    enum Konu: Int, CaseIterable, Hashable {
        case simdi, uyku, hareket, kalp, antrenman, genel

        var ad: String {
            switch self {
            case .simdi: return "Şimdi"
            case .uyku: return "Uyku"
            case .hareket: return "Hareket"
            case .kalp: return "Kalp ve toparlanma"
            case .antrenman: return "Antrenman"
            case .genel: return "Genel"
            }
        }
    }

    let id: String
    let tur: Tur
    let konu: Konu
    let simge: String
    let baslik: String
    let metin: String
    let neden: String
    let veri: [(String, String)]
    let oncelik: Int

    var renk: Color {
        switch tur {
        case .iyi: return Renk.adim
        case .bilgi: return Renk.oksijen
        case .dikkat: return Renk.kalori
        case .uyari: return Renk.kalp
        }
    }
}

struct GunDurumu {
    let baslik: String
    let altBaslik: String
    let simge: String
    let renk: Color
    let oneriler: [Oneri]
}

private struct Toplayici {
    var liste: [Oneri] = []

    mutating func ekle(_ id: String, _ tur: Oneri.Tur, _ konu: Oneri.Konu, _ simge: String, _ oncelik: Int,
                       baslik: String, metin: String, neden: String, veri: [(String, String)] = []) {
        liste.append(Oneri(id: id, tur: tur, konu: konu, simge: simge, baslik: baslik, metin: metin,
                           neden: neden, veri: veri, oncelik: oncelik))
    }

    func iceriyor(_ id: String) -> Bool { liste.contains { $0.id == id } }
}

private struct Baglam {
    let simdi: Date
    let saat: Int
    let dakika: Int
    let gunler: [Gun]
    let bugun: Gun?
    let dun: Gun?
    let gecmis: [Gun]
    let son7: [Gun]
    let adimHedefi: Int
    let uykuHedefi: Int
    let aktifSaatHedefi: Int
    let masaDk: Int
    let maks: Int

    var saatVerisiVar: Bool { gunler.contains { $0.uykuDk != nil || $0.nabizSeri != nil } }
}

@MainActor
enum Ozetleyici {
    static let yas = Ayar.simdi.yas ?? 30
    static var maksNabiz: Int { Int(208 - 0.7 * Double(yas)) }

    // MARK: Günlük

    static func gunluk(depo: SaglikDeposu, simdi: Date = Date(), masaDk: Int = 0) -> GunDurumu {
        let cal = Calendar.current
        let gunler = depo.son30
        let b = Baglam(simdi: simdi,
                       saat: cal.component(.hour, from: simdi),
                       dakika: cal.component(.minute, from: simdi),
                       gunler: gunler,
                       bugun: gunler.last,
                       dun: gunler.count >= 2 ? gunler[gunler.count - 2] : nil,
                       gecmis: Array(gunler.dropLast()),
                       son7: Array(gunler.suffix(7)),
                       adimHedefi: depo.adimHedefi,
                       uykuHedefi: depo.uykuHedefiDk,
                       aktifSaatHedefi: depo.aktifSaatHedefi,
                       masaDk: masaDk,
                       maks: maksNabiz)
        var t = Toplayici()
        simdiKurallari(b, &t)
        uykuKurallari(b, &t)
        hareketKurallari(b, &t)
        kalpKurallari(b, &t)
        antrenmanKurallari(b, &t)
        if t.liste.isEmpty { ozetKurali(b, &t) }

        let sirali = t.liste.sorted { $0.oncelik > $1.oncelik }
        let uyari = sirali.contains { $0.tur == .uyari }
        let dikkat = sirali.filter { $0.tur == .dikkat }.count
        let iyi = sirali.filter { $0.tur == .iyi }.count
        let sayilar = "\(sirali.count) öneri" + (dikkat > 0 ? " · \(dikkat) dikkat" : "") + (iyi > 0 ? " · \(iyi) iyi haber" : "")
        if uyari {
            return GunDurumu(baslik: "Dikkat etmen gereken bir şey var", altBaslik: sayilar,
                             simge: "exclamationmark.triangle.fill", renk: Renk.kalp, oneriler: sirali)
        }
        if dikkat >= 3 {
            return GunDurumu(baslik: "Toparlanma günü", altBaslik: "Bugün kendini zorlama · " + sayilar,
                             simge: "leaf.fill", renk: Renk.kalori, oneriler: sirali)
        }
        if dikkat >= 1 {
            return GunDurumu(baslik: "Fena değil, birkaç düzeltme", altBaslik: sayilar,
                             simge: "hand.thumbsup.fill", renk: Renk.oksijen, oneriler: sirali)
        }
        if iyi >= 1 {
            return GunDurumu(baslik: "Güzel gidiyorsun", altBaslik: "Bu tempoyu koru · " + sayilar,
                             simge: "sparkles", renk: Renk.adim, oneriler: sirali)
        }
        return GunDurumu(baslik: "Gün yeni başlıyor", altBaslik: sayilar,
                         simge: "sun.max.fill", renk: Renk.oksijen, oneriler: sirali)
    }

    // MARK: Yardımcılar

    static func ort(_ xs: [Int]) -> Double? {
        xs.isEmpty ? nil : Double(xs.reduce(0, +)) / Double(xs.count)
    }

    static func saatYazi(_ h: Double) -> String {
        var m = Int((h * 60).rounded()) % (24 * 60)
        if m < 0 { m += 24 * 60 }
        return String(format: "%02d:%02d", m / 60, m % 60)
    }

    static func saatDegeri(_ d: Date) -> Double {
        let c = Calendar.current
        return Double(c.component(.hour, from: d)) + Double(c.component(.minute, from: d)) / 60
    }

    // Akşam yatışları gece yarısını geçebildiği için 12'den küçük saatleri 24 ekleyerek sıralar.
    static func yatisSaati(_ g: Gun) -> Double? {
        guard let d = Tarih.coz(g.uykuBas) else { return nil }
        let h = saatDegeri(d)
        return h < 12 ? h + 24 : h
    }

    static func km(_ x: Double) -> String {
        String(format: "%.1f km", x).replacingOccurrences(of: ".", with: ",")
    }

    private static func dinlenmeTabani(_ b: Baglam) -> Int {
        if let d = b.bugun?.dinlenme { return d }
        if let o = ort(b.gecmis.compactMap(\.dinlenme)) { return Int(o) }
        if let m = b.bugun?.nabizMin { return m + 5 }
        return 60
    }

    // MARK: Şimdi

    private static func simdiKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let dk = b.masaDk
        let simdiYazi = Tarih.saat.string(from: b.simdi)

        if b.saat < 5 && macBasinda {
            t.ekle("gece-ekran", .dikkat, .simdi, "moon.haze.fill", 88,
                   baslik: "Saat \(simdiYazi), hâlâ ekran başındasın",
                   metin: "Yarın verimli olmak istiyorsan şimdi bırakmak en iyisi. Parlaklığı en aza indir, yarım kalan işi tek cümleyle not al ve 15 dakika içinde yatağa geç.",
                   neden: "Gece ekran ışığı ve zihinsel uyarılma, uyku hormonu melatoninin salgılanmasını geciktirir. Gece kazanılan saat genelde ertesi gün dikkat kaybı olarak geri ödenir.",
                   veri: [("Saat", simdiYazi), ("Kesintisiz ekran", dk > 0 ? "\(dk) dk" : "az önce")])
        }

        if dk >= 50 {
            t.ekle("masa-uzun", .dikkat, .simdi, "figure.stand", 78,
                   baslik: "\(dk) dakikadır aralıksız Mac başındasın",
                   metin: "5 dakika kalk: su doldur, pencereden uzağa bak, omuzlarını ve bileklerini çevir. Döndüğünde odaklanman tazelenmiş olur.",
                   neden: "Kesintisiz 45–60 dakika çalışmadan sonra dikkat belirgin düşer, kısa bir mola performansı geri getirir. Uzun oturuşu bölmek dolaşım ve kan şekeri için de iyidir.",
                   veri: [("Kesintisiz", "\(dk) dk"), ("Önerilen blok", "45–50 dk"), ("Mola", "5–10 dk")])
        } else if dk >= 20 {
            t.ekle("goz", .bilgi, .simdi, "eye.fill", 44,
                   baslik: "Gözlerini dinlendir: 20-20-20",
                   metin: "20 saniye boyunca 6 metre kadar uzağa bak ve birkaç kez bilinçli göz kırp. Yazı küçükse ekranı biraz büyüt.",
                   neden: "Ekrana bakarken göz kırpma belirgin azalır, yakına odaklanan göz kasları yorulur. 20 dakikada bir 20 saniye uzağa bakmak dijital göz yorgunluğunu azaltır.",
                   veri: [("Kesintisiz", "\(dk) dk"), ("Sıradaki mola", "\(max(50 - dk, 0)) dk sonra")])
        }

        if b.saat >= 22 || (b.saat == 21 && b.dakika >= 30) {
            let kalkislar = b.son7.compactMap { g -> Double? in Tarih.coz(g.uykuBit).map(saatDegeri) }.sorted()
            let kalkis = kalkislar.count >= 3 ? kalkislar[kalkislar.count / 2] : 7.5
            var yatis = kalkis - Double(b.uykuHedefi) / 60
            if yatis < 0 { yatis += 24 }
            let simdiH = Double(b.saat) + Double(b.dakika) / 60
            let gecti = (simdiH < 12 ? simdiH + 24 : simdiH) > (yatis < 12 ? yatis + 24 : yatis)
            t.ekle("yatis", gecti ? .dikkat : .bilgi, .simdi, "bed.double.fill", gecti ? 80 : 58,
                   baslik: gecti ? "Yatış saatin geçti: \(saatYazi(yatis))" : "Bu geceki yatış saatin: \(saatYazi(yatis))",
                   metin: "Ortalama kalkış saatin \(saatYazi(kalkis)); \(Bicim.sure(b.uykuHedefi)) uyku için bu saatte yatakta olman gerekiyor. Son yarım saati ekransız geçir, ışıkları kıs.",
                   neden: "Melatonin karanlıkta salgılanmaya başlar, ekran ışığı bunu geciktirir. Her gece aynı saatte yatmak uykuya dalmayı hızlandırır ve sabah kalkmayı kolaylaştırır.",
                   veri: [("Ortalama kalkış", saatYazi(kalkis)), ("Uyku hedefi", Bicim.sure(b.uykuHedefi)), ("Yatış", saatYazi(yatis))])
        }

        if (13..<17).contains(b.saat), let uyku = b.bugun?.uykuDk, uyku < b.uykuHedefi - 30 {
            t.ekle("ogleden-sonra", .bilgi, .simdi, "cup.and.saucer.fill", 52,
                   baslik: "Öğleden sonra düşüşüne hazırlıklı ol",
                   metin: "Az uyuduğun günlerde 14–16 arası enerji düşer. Kahve yerine 10 dakikalık yürüyüş ya da 15:00'ten önce 15–20 dakikalık şekerleme dene.",
                   neden: "Vücut saatinde öğleden sonra doğal bir uyanıklık düşüşü var, uyku açığı bunu büyütür. 14:00'ten sonra alınan kafein gece uykusunu kısaltıp ertesi günü de etkiler.",
                   veri: [("Bu gece uyku", Bicim.sure(uyku)), ("Hedef", Bicim.sure(b.uykuHedefi))])
        }

        if (7..<11).contains(b.saat), let adim = b.bugun?.adim, adim < 1500 {
            var v: [(String, String)] = [("Şu ana kadar", "\(Bicim.sayi(adim)) adım")]
            if let k = Tarih.coz(b.bugun?.uykuBit) { v.insert(("Kalkış", Tarih.saat.string(from: k)), at: 0) }
            t.ekle("sabah-isik", .bilgi, .simdi, "sun.max.fill", 32,
                   baslik: "Güne gün ışığıyla başla",
                   metin: "10–15 dakikalık bir dış yürüyüş yap; bulutlu havada bile dışarıdaki ışık iç mekândan kat kat güçlü. Kahvaltıyı pencere kenarında yapmak da işe yarar.",
                   neden: "Sabah gün ışığı vücut saatini öne çekerek akşam uykunun vaktinde gelmesini sağlar; uyanıklığı ve ruh halini de destekler.",
                   veri: v)
        }

        // Yarın sabahın havası (evden çıkış saatleri)
        if b.saat >= 17, let y = HavaDurumu.shared.yarinSabah {
            let tahmin: [(String, String)] = [("Yarın 07–09", "\(Int(y.sicaklik.rounded()))°"), ("Yağış olasılığı", "%\(y.yagis)"), ("Durum", HavaDurumu.ad(y.kod))]
            if y.yagis >= 50 {
                t.ekle("hava-yagmur", .bilgi, .simdi, "umbrella.fill", 50,
                       baslik: "Yarın sabah yağış bekleniyor: %\(y.yagis)",
                       metin: "Şemsiyeyi ve su geçirmeyen bir şeyi bu akşamdan çantana koy; yolda ıslanmazsın.",
                       neden: "Tahmin Open-Meteo'dan, ayarladığın şehir için yarın 07:00–09:00 arasındaki en yüksek yağış olasılığı. %50 ve üstünde yağmura denk gelme ihtimalin yüksek.",
                       veri: tahmin)
            } else if y.sicaklik <= 2 {
                t.ekle("hava-soguk", .bilgi, .simdi, "thermometer.snowflake", 48,
                       baslik: "Yarın sabah \(Int(y.sicaklik.rounded()))°, buzlanma olabilir",
                       metin: "Kat kat giyin, eldiven ve bere al; kaldırımlarda buzlanmaya dikkat et.",
                       neden: "Sıfıra yakın sıcaklıkta nemli yüzeyler sabah saatlerinde donar. İnce katmanlar tek kalın montan daha iyi ısıtır çünkü aralarında hava hapsolur.",
                       veri: tahmin)
            }
        }

    }

    // MARK: Uyku

    private static func uykuKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let hedef = b.uykuHedefi
        let sureler7 = b.son7.compactMap(\.uykuDk)

        if let g = b.bugun, let dk = g.uykuDk {
            let fark = dk - hedef
            var v: [(String, String)] = [("Bu gece", Bicim.sure(dk)), ("Hedef", Bicim.sure(hedef))]
            if sureler7.count >= 3, let o = ort(sureler7) { v.append(("7 gece ort.", Bicim.sure(Int(o)))) }
            if let b0 = Tarih.coz(g.uykuBas), let b1 = Tarih.coz(g.uykuBit) {
                v.append(("Yatış", Tarih.saat.string(from: b0)))
                v.append(("Kalkış", Tarih.saat.string(from: b1)))
            }

            if fark <= -90 {
                t.ekle("uyku-az", .dikkat, .uyku, "moon.zzz.fill", 90,
                       baslik: "Uykun \(Bicim.sure(-fark)) eksik kaldı",
                       metin: "Öğleden sonra 15:00'ten önce 20 dakikalık şekerleme ve bu akşam bir saat erken yatmak açığı toparlar. 14:00'ten sonra kahve, çay ve enerji içeceğini bırak.",
                       neden: "Uyku eksikliği ertesi gün dikkati, tepki süresini ve öğrenilenin hafızaya yerleşmesini doğrudan düşürür. Kafeinin vücuttan yarı yarıya atılması ~5 saat sürer; yatmadan 6 saat önce alınan kafein bile uykuyu kısaltabilir.",
                       veri: v)
            } else if fark < -30 {
                t.ekle("uyku-biraz", .bilgi, .uyku, "moon.fill", 40,
                       baslik: "Uykun hedefe yakın: \(Bicim.sure(dk))",
                       metin: "Hedefe \(Bicim.sure(-fark)) kaldı. Bu akşam yarım saat erken yatman açığı kapatır; sabah kalkış saatini değiştirme.",
                       neden: "20–25 yaş için önerilen uyku 7–9 saat. Küçük açıklar fark edilmeden birikir; düzeltmenin en kolay yolu kalkışı sabit tutup yatışı öne çekmek.",
                       veri: v)
            } else if fark > 150 {
                t.ekle("uyku-cok", .bilgi, .uyku, "zzz", 38,
                       baslik: "Uzun uyudun: \(Bicim.sure(dk))",
                       metin: "Vücudun büyük ihtimalle birikmiş uyku borcunu kapattı. Uyanınca 10–15 dakika gün ışığına çık, bugün şekerleme yapma ki bu gece vaktinde uykun gelsin.",
                       neden: "Tek seferlik uzun uyku zararsızdır, önceki gecelerin açığını kapatır. Sürekli 10 saati geçiyorsa yorgunluk, hastalık ya da ruh hali düşüklüğünün işareti olabilir.",
                       veri: v)
            } else {
                t.ekle("uyku-iyi", .iyi, .uyku, "moon.stars.fill", 30,
                       baslik: "İyi uyudun: \(Bicim.sure(dk))",
                       metin: "Hedef karşılandı. Dikkat ve hafıza için en verimli gün bugün: en zor konuyu günün ilk yarısına koy, tekrarları akşama bırak.",
                       neden: "Hafıza pekiştirme uykuda gerçekleşir; iyi uyunan bir geceden sonraki gün yeni bilgi öğrenme kapasitesi en yüksek seviyededir.",
                       veri: v)
            }

            if let evre = g.uykuEvre, !evre.isEmpty {
                let toplam = max(evre.values.reduce(0, +), 1)
                let derin = evre["derin"] ?? 0
                let rem = evre["REM"] ?? 0
                let uyanik = (evre["uyanık"] ?? 0) + (evre["yatakta uyanık"] ?? 0)
                let dY = derin * 100 / toplam
                let rY = rem * 100 / toplam
                let derinNeden = "Derin uyku (N3) vücudun onarımı, bağışıklık ve büyüme hormonu salgısı için en önemli evre; yetişkinlerde kabaca %13–23 arası. Bilek saatleri evreleri yaklaşık tahmin eder, tek geceye değil birkaç günlük eğilime bak."
                if derin > 0 && dY < 13 {
                    t.ekle("derin-az", .bilgi, .uyku, "bed.double.fill", 45,
                           baslik: "Derin uyku az: %\(dY)",
                           metin: "Yatmadan önceki bir saatte ekranı kıs, ağır yemek yeme, odayı serin tut (18–20 °C). Yatmaya bir saatten az kala yapılan yoğun spor da uykuya geçişi zorlaştırabilir.",
                           neden: derinNeden,
                           veri: [("Derin", Bicim.sure(derin)), ("Oran", "%\(dY)"), ("Beklenen", "%13–23")])
                } else if dY >= 20 {
                    t.ekle("derin-iyi", .iyi, .uyku, "bolt.heart.fill", 26,
                           baslik: "Derin uykun güçlü: %\(dY)",
                           metin: "Vücudun fiziksel olarak iyi toparlanmış. Antrenman ya da yoğun bir gün için uygun.",
                           neden: derinNeden,
                           veri: [("Derin", Bicim.sure(derin)), ("Oran", "%\(dY)")])
                }
                let remNeden = "REM evresi öğrenilen bilgilerin ve duyguların işlenmesinde rol oynar. Yetişkinlerde uykunun yaklaşık %20–25'i REM'dir ve çoğu gecenin son saatlerinde gelir."
                if rem > 0 && rY < 15 {
                    t.ekle("rem-az", .bilgi, .uyku, "brain.head.profile", 43,
                           baslik: "REM uykusu az: %\(rY)",
                           metin: "Erken kesilen uyku en çok REM'den çalar. Kalkış saatini sabit tut, uykuyu sabahtan değil akşamdan uzat.",
                           neden: remNeden,
                           veri: [("REM", Bicim.sure(rem)), ("Oran", "%\(rY)"), ("Beklenen", "%20–25")])
                } else if rY >= 22 {
                    t.ekle("rem-iyi", .iyi, .uyku, "brain.head.profile", 24,
                           baslik: "REM bol: %\(rY)",
                           metin: "Dün öğrendiklerinin pekişmesi için iyi bir gece. Bugün dünkü konuyu kısa bir tekrarla bağlarsan kalıcılığı artar.",
                           neden: remNeden,
                           veri: [("REM", Bicim.sure(rem)), ("Oran", "%\(rY)")])
                }
                if uyanik >= 35 {
                    t.ekle("uyanik", .bilgi, .uyku, "eye.fill", 42,
                           baslik: "Gece \(Bicim.sure(uyanik)) uyanık geçti",
                           metin: "Akşam geç saatte sıvıyı ve kafeini azalt, uyanınca telefona bakma. Gürültü ya da ışık varsa kulak tıkacı ve göz bandı işe yarar.",
                           neden: "Bölünen uyku, toplam süre aynı olsa bile daha az dinlendirir; her uyanış uyku döngüsünü bölüp derin uykuyu azaltır.",
                           veri: [("Uyanık", Bicim.sure(uyanik)), ("Uykunun", "%\(uyanik * 100 / toplam)")])
                }
            }

            if let y = yatisSaati(g), y >= 26 {
                t.ekle("gec-yatis", .dikkat, .uyku, "moon.haze.fill", 62,
                       baslik: "Dün geceki yatış saatin: \(saatYazi(y))",
                       metin: "Bu akşam yatışı 15'er dakika öne çek; 3–4 gecede düzene girer. Sabah kalkar kalkmaz gün ışığı almak bu kaymayı hızlandırır.",
                       neden: "Vücut saati günde en fazla yaklaşık bir saat kaydırılabilir. Geç yatıp ders için erken kalkmak, kronik uyku borcunun en sık sebebi.",
                       veri: [("Yatış", saatYazi(y)), ("Önerilen", "en geç 00:30")])
            }
        }

        // Art arda kısa geceler ve haftalık uyku borcu
        var seri = 0
        for g in b.gunler.reversed() {
            guard let dk = g.uykuDk, dk < 360 else { break }
            seri += 1
        }
        if seri >= 3 {
            let sonlar = Array(b.gunler.suffix(seri)).compactMap(\.uykuDk)
            t.ekle("uyku-seri", .dikkat, .uyku, "exclamationmark.triangle.fill", 92,
                   baslik: "\(seri) gecedir 6 saatin altındasın",
                   metin: "Bu gece hedefini tam uyumayı öncelik yap: çalışmayı erken bitir, telefonu yataktan uzak tut. Kısa uykulu günlerde yeni ve zor konu yerine tekrar yap.",
                   neden: "Araştırmalarda iki hafta boyunca gecede 6 saat uyuyanların dikkat performansı 1–2 gece hiç uyumamış gibi düştü; üstelik kendileri bu düşüşü fark etmedi.",
                   veri: [("Art arda", "\(seri) gece"), ("Ortalama", Bicim.sure(Int(ort(sonlar) ?? 0))), ("Hedef", Bicim.sure(hedef))])
        } else if sureler7.count >= 4 {
            let borc = sureler7.reduce(0) { $0 + max(hedef - $1, 0) }
            if borc >= 300 {
                t.ekle("uyku-borcu", .dikkat, .uyku, "hourglass", 66,
                       baslik: "Haftalık uyku borcu: \(Bicim.sure(borc))",
                       metin: "Bunu tek gecede kapatmaya çalışma; önümüzdeki 4–5 gece her gece 45–60 dakika erken yat. Hafta sonu öğlene kadar uyumak ritmi bozar.",
                       neden: "Uyku borcu birikir ve tek uzun uyku dikkat kaybını tamamen geri getirmez. Borcu birkaç geceye yayarak ödemek vücut saatini bozmadan toparlar.",
                       veri: [("7 gecede açık", Bicim.sure(borc)), ("Gece başına", Bicim.sure(borc / sureler7.count)), ("Ölçülen gece", "\(sureler7.count)")])
            }
        }

        // Yatış saati düzeni
        let yatislar = b.son7.compactMap(yatisSaati)
        if yatislar.count >= 4, let enGec = yatislar.max(), let enErken = yatislar.min() {
            let aralik = enGec - enErken
            if aralik >= 2 {
                t.ekle("duzensiz", .dikkat, .uyku, "clock.arrow.2.circlepath", 55,
                       baslik: "Yatış saatin \(Bicim.sure(Int(aralik * 60))) oynuyor",
                       metin: "Her gece aynı saatte (±30 dk) yatmayı dene; en kolay yol kalkış saatini sabitlemek.",
                       neden: "Vücut saati düzenden beslenir; yatış saati her gün değişince kısa uykudan bile fazla yorgunluk yapar. Sabit saatler uykuya dalmayı da hızlandırır.",
                       veri: [("En erken", saatYazi(enErken)), ("En geç", saatYazi(enGec)), ("Gece", "\(yatislar.count)")])
            } else if yatislar.count >= 5 && aralik <= 0.75 {
                t.ekle("tutarli", .iyi, .uyku, "checkmark.seal.fill", 28,
                       baslik: "Uyku saatin oturmuş",
                       metin: "Son \(yatislar.count) gecede yatış saatin \(Int(aralik * 60)) dakika içinde kaldı. Bu düzen dikkat ve ruh hali için en güçlü temellerden biri; böyle devam.",
                       neden: "Düzenli uyku saati toplam süre kadar önemli: vücut saati uykuya hazırlanmayı önceden başlatır, uykuya dalma hızlanır.",
                       veri: [("En erken", saatYazi(enErken)), ("En geç", saatYazi(enGec))])
            }
        }

        // Sosyal jet lag: hafta sonu ile hafta içi uyku ortası farkı (son 14 gün)
        var haftaIci: [Double] = []
        var haftaSonu: [Double] = []
        for g in b.gunler.suffix(14) {
            guard let bas = Tarih.coz(g.uykuBas), let dk = g.uykuDk else { continue }
            let orta = bas.addingTimeInterval(Double(dk) * 30)
            var h = saatDegeri(orta)
            if h > 18 { h -= 24 }
            let gun = Calendar.current.component(.weekday, from: orta)
            if gun == 1 || gun == 7 { haftaSonu.append(h) } else { haftaIci.append(h) }
        }
        if haftaSonu.count >= 2, haftaIci.count >= 3 {
            let fark = haftaSonu.reduce(0, +) / Double(haftaSonu.count) - haftaIci.reduce(0, +) / Double(haftaIci.count)
            if fark >= 1.5 {
                t.ekle("jetlag", .bilgi, .uyku, "airplane", 36,
                       baslik: "Hafta sonu jet lag'i: \(Bicim.sure(Int(fark * 60)))",
                       metin: "Hafta sonu uykunun ortası hafta içine göre bu kadar kayıyor; pazartesi sabahlarının zor geçmesinin sebebi bu. Hafta sonu kalkışı en fazla 1 saat ötele.",
                       neden: "Hafta içi ve hafta sonu arasındaki uyku saati farkına 'sosyal jet lag' denir; her hafta saat dilimi değiştirmek gibi etki yapar, yorgunluk ve dikkat sorunlarıyla ilişkilendirilir.",
                       veri: [("Hafta içi orta", saatYazi(haftaIci.reduce(0, +) / Double(haftaIci.count))),
                              ("Hafta sonu orta", saatYazi(haftaSonu.reduce(0, +) / Double(haftaSonu.count)))])
            }
        }
    }

    // MARK: Hareket

    private static func hareketKurallari(_ b: Baglam, _ t: inout Toplayici) {
        if !b.saatVerisiVar {
            t.ekle("telefon-adim", .bilgi, .genel, "iphone", 12,
                   baslik: "Adımlar şimdilik telefondan geliyor",
                   metin: "Telefon masada ya da çantadayken adım saymaz; gerçek hareketin buradakinden fazla olabilir. Saat bağlanınca adım, uyku ve nabız birlikte ölçülecek.",
                   neden: "Telefonun adım sayarı yalnız üzerinde taşındığında çalışır. Bilek cihazı gün boyu sürekli ölçer, uyku ve nabzı da ekler; öneriler de buna göre zenginleşir.",
                   veri: [("Kaynak", "telefon"), ("Uyku/nabız", "henüz yok")])
        }
        guard let g = b.bugun, let adim = g.adim else { return }
        let hedef = b.adimHedefi
        let eksik = max(hedef - adim, 0)
        let yuruyus = Int((Double(eksik) / 105).rounded(.up))
        let saatlik = g.adimSaatlik

        if adim >= hedef {
            var v: [(String, String)] = [("Adım", Bicim.sayi(adim)), ("Hedef", Bicim.sayi(hedef))]
            if let m = g.mesafeKm { v.append(("Mesafe", km(m))) }
            t.ekle("adim-tamam", .iyi, .hareket, "checkmark.seal.fill", 35,
                   baslik: "Adım hedefi tamam: \(Bicim.sayi(adim))",
                   metin: "Bugünkü hareket yeterli. Akşam 5–10 dakikalık esneme kasları gevşetir ve uykuya geçişi kolaylaştırır.",
                   neden: "Günde yaklaşık 7.000–8.000 adım, gençlerde uzun vadeli sağlık faydalarının büyük kısmını sağlar; bunun üstü kondisyonu ve ruh halini ek olarak destekler.",
                   veri: v)
        } else if b.saat >= 9 {
            let gecen = min(max(Double(b.saat - 8) + Double(b.dakika) / 60, 0), 14)
            let beklenen = Int(Double(hedef) * gecen / 14)
            let geri = beklenen - adim
            let v: [(String, String)] = [("Şu an", Bicim.sayi(adim)), ("Bu saatte beklenen", Bicim.sayi(beklenen)), ("Kalan", Bicim.sayi(eksik))]
            if b.saat >= 20 {
                t.ekle("adim-son", .bilgi, .hareket, "flag.checkered", 54,
                       baslik: "Hedefe \(Bicim.sayi(eksik)) adım kaldı",
                       metin: "Günü bitirmeden yaklaşık \(yuruyus) dakikalık bir akşam yürüyüşüyle hedef tamam. Yemekten sonra yaparsan sindirime ve uykuna da iyi gelir.",
                       neden: "Akşam yapılan hafif yürüyüş uykuyu bozmaz, aksine gevşemeye yardım eder; yoğun egzersizi ise yatmadan en az bir saat önce bitirmek daha iyi.",
                       veri: v)
            } else if geri > hedef / 5 {
                t.ekle("adim-geri", .dikkat, .hareket, "figure.walk", b.saat >= 18 ? 70 : 50,
                       baslik: "Hareket \(Bicim.sayi(geri)) adım geride",
                       metin: "Hedefe yaklaşık \(yuruyus) dakikalık tempolu yürüyüş kaldı. Ders aralarında 10'ar dakika yürümek ya da otobüsten bir durak önce inmek en kolay yol.",
                       neden: "Yürüyüş beyne giden kan akışını artırır; çalışma arasındaki kısa yürüyüşlerden sonra odaklanmanın toparlandığı gösterilmiş. Dakikada ~100 adım orta tempo sayılır.",
                       veri: v)
            } else {
                t.ekle("adim-yolda", .bilgi, .hareket, "figure.walk.motion", 20,
                       baslik: "Hareket yolunda: \(Bicim.sayi(adim))",
                       metin: "Bu saat için iyi gidiyorsun. Hedefe yaklaşık \(yuruyus) dakikalık yürüyüş kaldı.",
                       neden: "Hedefi gün içine yaymak akşam tek seferde tamamlamaktan daha faydalı; düzenli hareket uzun oturmanın etkisini azaltır.",
                       veri: v)
            }
        }

        if let s = saatlik, b.saat >= 10, b.saat <= 22 {
            let son2 = s[max(b.saat - 2, 0)..<b.saat].reduce(0, +)
            if son2 < 150 {
                t.ekle("hareketsiz", .dikkat, .hareket, "chair.fill", 65,
                       baslik: "2 saattir neredeyse hareketsizsin",
                       metin: "Son iki saatte \(son2) adım. 5 dakika kalk: su doldur, bir kat merdiven in-çık, omuzlarını çevir.",
                       neden: "Uzun kesintisiz oturmak, toplam egzersizden bağımsız olarak kan şekeri ve dolaşımı olumsuz etkiler; her 30–60 dakikada birkaç dakika kalkmak bu etkiyi büyük ölçüde azaltır.",
                       veri: [("Son 2 saat", "\(son2) adım"), ("Önerilen", "saatte 250+")])
            }
            if b.saat >= 17 {
                let bitis = min(b.saat - 1, 22)
                if bitis >= 8 {
                    let bos = s[8...bitis].filter { $0 < 100 }.count
                    if bos >= 6 {
                        t.ekle("oturma-toplam", .dikkat, .hareket, "sofa.fill", 47,
                               baslik: "Bugün \(bos) saat hareketsiz geçti",
                               metin: "Yarın çalışma bloklarını 50 dakikaya böl ve her bloğun sonunda 5–10 dakika yürü; adım hedefi de kendiliğinden dolar.",
                               neden: "Gün içine yayılmış küçük hareketler, akşam yapılan tek seferlik spordan farklı olarak uzun oturuşun metabolik etkisini doğrudan kırar.",
                               veri: [("Hareketsiz saat", "\(bos)"), ("Aktif saat", "\(s[8...bitis].filter { $0 >= 100 }.count)")])
                    }
                }
            }
            let aktif = s.filter { $0 >= 100 }.count
            if aktif >= b.aktifSaatHedefi {
                t.ekle("aktif-saat", .iyi, .hareket, "figure.stand", 27,
                       baslik: "Aktif saat hedefi tamam: \(aktif)/\(b.aktifSaatHedefi)",
                       metin: "Gün boyunca saatte en az bir kez hareket ettin; uzun oturuşları bölmek tam olarak bu.",
                       neden: "Saat başı kısa hareket dolaşımı ve kan şekeri dengesini korur; saatindeki mavi halka da bu fikre dayanıyor.",
                       veri: [("Aktif saat", "\(aktif)"), ("Hedef", "\(b.aktifSaatHedefi)")])
            }
            if (19...21).contains(b.saat), s[b.saat - 1] < 300 {
                t.ekle("aksam-yuruyus", .bilgi, .hareket, "fork.knife", 37,
                       baslik: "Akşam yemeğinden sonra 10 dakika yürü",
                       metin: "Son bir saatte \(s[b.saat - 1]) adım. Yemekten sonraki kısa bir tur hem sindirime hem uykuya iyi gelir.",
                       neden: "Yemekten sonraki kısa yürüyüş (2–15 dakika bile) kan şekeri yükselmesini belirgin azaltır ve ağır yemek sonrası çöküş hissini hafifletir.",
                       veri: [("Son 1 saat", "\(s[b.saat - 1]) adım")])
            }
        }

        // Seri, rekor, dünkü düşük gün
        var seri = 0
        let bugunTamam = adim >= hedef
        for gun in (bugunTamam ? b.gunler : b.gecmis).reversed() {
            guard (gun.adim ?? 0) >= hedef else { break }
            seri += 1
        }
        if seri >= 3 {
            t.ekle("adim-seri", .iyi, .hareket, "flame.fill", 33,
                   baslik: "\(seri) gündür adım hedefi tamam",
                   metin: bugunTamam ? "Seri devam ediyor; yarın da aynı tempo." : "Seriyi bozmamak için bugün \(Bicim.sayi(eksik)) adım kaldı (~\(yuruyus) dk yürüyüş).",
                   neden: "Alışkanlıklar tekrarla otomatikleşir; düzenli hareket serisi motivasyonu da kendi kendine besler.",
                   veri: [("Seri", "\(seri) gün"), ("Hedef", Bicim.sayi(hedef))])
        }
        let onceki = b.gecmis.compactMap(\.adim)
        if onceki.count >= 7, let enIyi = onceki.max(), adim > enIyi, adim >= 5000 {
            t.ekle("adim-rekor", .iyi, .hareket, "trophy.fill", 41,
                   baslik: "30 günün rekoru: \(Bicim.sayi(adim)) adım",
                   metin: "Son 30 günün en hareketli günü. Bu gece iyi uyku kasları ve enerjiyi toparlar; yarın hafif tempo yeterli.",
                   neden: "Normalden belirgin hareketli günlerin ardından toparlanma için uyku ve su ihtiyacı artar.",
                   veri: [("Bugün", Bicim.sayi(adim)), ("Önceki rekor", Bicim.sayi(enIyi))])
        }
        if let d = b.dun?.adim, d < 3000, b.saat < 15, !bugunTamam {
            t.ekle("dun-dusuk", .bilgi, .hareket, "arrow.uturn.up", 39,
                   baslik: "Dün çok az hareket: \(Bicim.sayi(d)) adım",
                   metin: "Bugün telafi için ekstra 20 dakikalık yürüyüş planla; öğle arasında kısa bir tur ya da otobüsten bir durak önce inmek yeter.",
                   neden: "Az hareketli günler art arda gelince kondisyon ve uyku kalitesi hızla düşer; tek günlük düşüş ertesi gün telafi edilirse etkisi kalmaz.",
                   veri: [("Dün", Bicim.sayi(d)), ("Hedef", Bicim.sayi(hedef))])
        }

        // Haftalık trend
        let buHafta = b.son7.compactMap(\.adim)
        let gecenHafta = Array(b.gunler.dropLast(7).suffix(7)).compactMap(\.adim)
        if buHafta.count >= 4, gecenHafta.count >= 4, let a = ort(buHafta), let o = ort(gecenHafta), o > 0 {
            let degisim = (a - o) / o * 100
            if abs(degisim) >= 15 {
                let artti = degisim > 0
                t.ekle("trend", artti ? .iyi : .bilgi, .hareket, artti ? "arrow.up.right" : "arrow.down.right", 25,
                       baslik: artti ? "Bu hafta %\(Int(degisim)) daha hareketlisin" : "Bu hafta hareket %\(Int(-degisim)) düştü",
                       metin: artti ? "Günlük ortalaman \(Bicim.sayi(Int(a))) adıma çıktı. Böyle devam." : "Günlük ortalaman \(Bicim.sayi(Int(a))) adım. Sınav dönemi masa başını artırır; her gün en az bir yürüyüş planla.",
                       neden: artti ? "Kademeli artış kondisyonu sakatlık riski olmadan geliştirir; haftalık %10–20 artış sürdürülebilir bir tempo." : "Yoğun dönemlerde hareket fark edilmeden düşer; haftalık ortalamaya bakmak bunu tek tek günlerden daha erken yakalar.",
                       veri: [("Bu hafta ort.", Bicim.sayi(Int(a))), ("Geçen hafta", Bicim.sayi(Int(o)))])
            }
        }
    }

    // MARK: Kalp ve toparlanma

    private static func kalpKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let dinlenmeGecmis = b.gecmis.compactMap(\.dinlenme)
        let dinlenmeNeden = "Dinlenme nabzı, vücudun ne kadar toparlandığının en basit göstergesi. Kişisel ortalamanın 5+ üstüne çıkması genelde az uyku, stres, yoğun antrenman, susuzluk ya da başlayan bir hastalığa işaret eder; düşmesi iyi toparlanmayı gösterir."
        if let d = b.bugun?.dinlenme, dinlenmeGecmis.count >= 5, let taban = ort(dinlenmeGecmis) {
            let v: [(String, String)] = [("Bugün", "\(d) bpm"), ("30 gün ort.", "\(Int(taban)) bpm"), ("Fark", String(format: "%+d", d - Int(taban)))]
            if Double(d) >= taban + 5 {
                t.ekle("dinlenme-yuksek", .dikkat, .kalp, "heart.text.square.fill", 80,
                       baslik: "Dinlenme nabzın yüksek: \(d) bpm",
                       metin: "Normalin \(Int(taban)). Bugün ağır antrenman yapma, bol su iç, erken yat. Birkaç gün sürerse ve halsizlik ya da ateş varsa doktora görün.",
                       neden: dinlenmeNeden, veri: v)
            } else if Double(d) <= taban - 3 {
                t.ekle("dinlenme-iyi", .iyi, .kalp, "heart.fill", 30,
                       baslik: "Kalbin dinlenmiş: \(d) bpm",
                       metin: "Dinlenme nabzın normalinden düşük, vücudun iyi toparlanmış. Zor bir antrenman ya da yoğun çalışma için iyi gün.",
                       neden: dinlenmeNeden, veri: v)
            }
        }

        // 7 günlük dinlenme nabzı eğilimi
        let son7 = b.son7.compactMap(\.dinlenme)
        let onceki21 = Array(b.gunler.dropLast(7).suffix(21)).compactMap(\.dinlenme)
        if son7.count >= 5, onceki21.count >= 10, let a = ort(son7), let o = ort(onceki21) {
            let fark = a - o
            if fark >= 3 {
                t.ekle("dinlenme-trend", .dikkat, .kalp, "chart.line.uptrend.xyaxis", 63,
                       baslik: "Dinlenme nabzın bir haftadır yükseliyor",
                       metin: "Son 7 gün ortalaman \(Int(a)), önceki üç hafta \(Int(o)). Bu hafta uyku düzenine ve antrenman yüküne bak, 1–2 tam dinlenme günü ekle.",
                       neden: "Dinlenme nabzındaki kalıcı artış, yetersiz toparlanmanın ve süregelen stresin en güvenilir göstergelerinden biri; tek günlük yükselişten çok daha anlamlıdır.",
                       veri: [("Son 7 gün", "\(Int(a)) bpm"), ("Önceki 3 hafta", "\(Int(o)) bpm")])
            } else if fark <= -3 {
                t.ekle("kondisyon", .iyi, .kalp, "chart.line.downtrend.xyaxis", 34,
                       baslik: "Kondisyonun gelişiyor",
                       metin: "Dinlenme nabzın son haftada önceki üç haftaya göre \(Int(-fark)) bpm düştü. Yaptığın hareket karşılığını veriyor.",
                       neden: "Kalp kondisyon kazandıkça her atışta daha çok kan pompalar; bu yüzden dinlenme nabzı haftalar içinde düşer.",
                       veri: [("Son 7 gün", "\(Int(a)) bpm"), ("Önceki 3 hafta", "\(Int(o)) bpm")])
            }
        }

        // HRV
        let hrvGecmis = b.gecmis.compactMap { $0.hrvGece.map { Int($0.rounded()) } }
        let hrvNeden = "HRV, kalp atımları arasındaki sürenin değişkenliği. Yüksekken vücut dinlenme modundadır; kişisel ortalamanın belirgin altına inmesi yorgunluk, stres, az uyku ya da hastalık habercisi olabilir."
        if let h = b.bugun?.hrvGece.map({ Int($0.rounded()) }), hrvGecmis.count >= 5, let taban = ort(hrvGecmis) {
            let v: [(String, String)] = [("Bugün", "\(h) ms"), ("Ortalama", "\(Int(taban)) ms")]
            if Double(h) < taban * 0.8 {
                t.ekle("hrv-dusuk", .dikkat, .kalp, "waveform.path.ecg", 60,
                       baslik: "Toparlanma düşük: HRV \(h) ms",
                       metin: "Ortalamanın belirgin altındasın; vücut yorgun ya da stresli. Bugün hafif tempo: yürüyüş evet, ağır spor hayır. Akşam 10 dakika sakin nefes egzersizi iyi gelir.",
                       neden: hrvNeden, veri: v)
            } else if Double(h) >= taban * 1.15 {
                t.ekle("hrv-iyi", .iyi, .kalp, "waveform.path.ecg", 29,
                       baslik: "Toparlanman çok iyi: HRV \(h) ms",
                       metin: "Ortalamanın üstündesin. Zor bir antrenman ya da uzun bir çalışma günü için vücut hazır.",
                       neden: hrvNeden, veri: v)
            }
        }

        // Kan oksijeni
        if let s = b.bugun?.spo2, s < 94 {
            t.ekle("spo2", s < 92 ? .uyari : .bilgi, .kalp, "lungs.fill", s < 92 ? 95 : 50,
                   baslik: "Kan oksijeni düşük ölçülmüş: %\(s)",
                   metin: "Saati bileğinin bir parmak üstüne sıkıca takıp otururken tekrar ölç. Tekrar %92'nin altında çıkıyorsa ve nefes darlığın varsa bir sağlık kuruluşuna başvur.",
                   neden: "Normal kan oksijeni %95–100. Bilekten optik ölçüm hareket, soğuk el ve gevşek kayışla kolayca yanlış düşük çıkar; tek ölçüme değil tekrarlayan ölçümlere bak.",
                   veri: [("Ortalama", "%\(s)"), ("Normal", "%95–100")])
        }

        let taban = dinlenmeTabani(b)

        // Uykudaki nabız
        if let g = b.bugun, let bas = Tarih.coz(g.uykuBas), let bit = Tarih.coz(g.uykuBit) {
            let noktalar = ((b.dun?.nabizSeri ?? []) + (g.nabizSeri ?? [])).compactMap { n -> Int? in
                guard let z = Tarih.coz(n.t), z >= bas, z <= bit else { return nil }
                return n.v
            }
            if noktalar.count >= 8, let o = ort(noktalar), o >= Double(taban + 10) {
                t.ekle("gece-nabiz", .bilgi, .kalp, "bed.double.circle.fill", 49,
                       baslik: "Uykuda nabzın yüksek seyretmiş: ort \(Int(o))",
                       metin: "Akşam yemeğini yatmadan 3 saat önce bitir, akşam kafein alma, ağır antrenmanı akşamın erken saatine çek.",
                       neden: "Uykuda nabız normalde günün en düşük seviyesine iner; yüksek kalması vücudun gece tam dinlenemediğini gösterir. Geç ve ağır yemek, kafein, geç antrenman, stres ya da başlayan bir hastalık sık sebeplerdir.",
                       veri: [("Uykuda ort.", "\(Int(o)) bpm"), ("Dinlenme", "\(taban) bpm")])
            }
        }

        // Hareketsizken nabız yükselmeleri
        if let g = b.bugun, let seri = g.nabizSeri, let saatlik = g.adimSaatlik {
            var saatler: [Int] = []
            for n in seri where n.v >= taban + 30 {
                guard let z = Tarih.coz(n.t) else { continue }
                let h = Calendar.current.component(.hour, from: z)
                if (8...23).contains(h), saatlik[h] < 300, !saatler.contains(h) { saatler.append(h) }
            }
            if saatler.count >= 2 {
                let liste = saatler.prefix(4).map { String(format: "%02d:00", $0) }.joined(separator: ", ")
                t.ekle("stres", .bilgi, .kalp, "bolt.heart.fill", 57,
                       baslik: "Hareketsizken nabzın \(saatler.count) kez yükseldi",
                       metin: "\(liste) civarında yerinden kalkmadan nabzın 30+ arttı. Bu anlar genelde kahve, stres ya da yoğun odaklanma anlarıdır; o saatlerde ne yaptığını hatırlamaya çalış.",
                       neden: "Hareket olmadan yükselen nabız, sempatik sinir sisteminin ('savaş ya da kaç') devreye girdiğini gösterir. Sık tekrarlıyorsa kısa nefes molaları (4 saniye al, 6 saniye ver) sistemi sakinleştirir.",
                       veri: [("Dinlenme", "\(taban) bpm"), ("Eşik", "\(taban + 30) bpm"), ("Kaç saat", "\(saatler.count)")])
            }
        }

        // Antrenmansız günde yüksek zirve
        if let g = b.bugun, let mx = g.nabizMax, (g.antrenman ?? []).isEmpty, Double(mx) >= Double(b.maks) * 0.85 {
            t.ekle("zirve", .bilgi, .kalp, "chart.line.uptrend.xyaxis", 48,
                   baslik: "Bugünkü en yüksek nabzın: \(mx) bpm",
                   metin: "Antrenman kaydı yokken maksimum nabzına çok yaklaşmışsın. Koşturma ya da merdivense normal; otururken olduysa ve çarpıntı hissettiysen not al, tekrar ederse doktora danış.",
                   neden: "Günlük hayatta nabzın kısa süre yükselmesi normaldir; önemli olan hareketsizken ve belirtilerle birlikte yükselmesidir. Bilek sensörü hareket sırasında ara sıra yanlış yüksek okuyabilir.",
                   veri: [("En yüksek", "\(mx) bpm"), ("Tahmini maksimum", "\(b.maks) bpm")])
        }

        // Kilo değişimi
        let kilolar = b.gunler.suffix(14).compactMap { g in g.kilo.map { (g.tarih, $0) } }
        if kilolar.count >= 2, let ilk = kilolar.first, let son = kilolar.last {
            let fark = son.1 - ilk.1
            let gun = max(Calendar.current.dateComponents([.day], from: ilk.0, to: son.0).day ?? 0, 1)
            if abs(fark) >= 1.0 && gun <= 10 {
                t.ekle("kilo", .bilgi, .genel, "scalemass.fill", 31,
                       baslik: String(format: "Kilon %d günde %+.1f kg değişti", gun, fark).replacingOccurrences(of: ".", with: ","),
                       metin: "Kısa sürede görülen bu değişimin çoğu su ve sindirim içeriğidir. Her gün aynı saatte (sabah, tuvaletten sonra) tartılırsan eğilim daha net görünür.",
                       neden: "Vücut ağırlığı gün içinde 1–2 kg oynayabilir; gerçek yağ ya da kas değişimi haftalar içinde görünür.",
                       veri: [("İlk", String(format: "%.1f kg", ilk.1)), ("Son", String(format: "%.1f kg", son.1))])
            }
        }
    }

    // MARK: Antrenman

    private static func antrenmanKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let bugunku = b.bugun?.antrenman ?? []
        if !bugunku.isEmpty {
            let dk = bugunku.reduce(0) { $0 + $1.dk }
            let enYuksek = bugunku.compactMap(\.nabiz).max()
            let oran = enYuksek.map { Double($0) / Double(b.maks) } ?? 0
            var v: [(String, String)] = [("Tür", bugunku.map { Antrenman.ad($0.tur) }.joined(separator: ", ")), ("Süre", "\(dk) dk")]
            let mesafe = bugunku.compactMap(\.km).reduce(0, +)
            if mesafe > 0 { v.append(("Mesafe", km(mesafe))) }
            if let n = enYuksek { v.append(("Ort. nabız", "\(n) bpm")) }
            if oran >= 0.8 {
                t.ekle("antrenman", .iyi, .antrenman, "flame.fill", 46,
                       baslik: "Yoğun antrenman: \(dk) dk",
                       metin: "Ortalama nabzın maksimumunun %\(Int(oran * 100)) seviyesinde, yüksek yoğunluk. Sonraki 2 saatte protein ve su al; yarın hafif gün yap, aynı kas grubunu 48 saat dinlendir.",
                       neden: "Kaslar antrenman sırasında değil, sonrasındaki toparlanmada güçlenir. Yoğun seanslardan sonra 24–48 saat hafif tempo ve iyi uyku bu süreci tamamlar.",
                       veri: v)
            } else {
                t.ekle("antrenman", .iyi, .antrenman, "figure.run", 34,
                       baslik: "Bugün \(dk) dk antrenman",
                       metin: "Toparlanması kolay, orta tempolu bir seans. Su içmen ve bu gece iyi uyuman yeterli.",
                       neden: "Orta yoğunlukta egzersiz kalp-damar sağlığını, uyku kalitesini ve ruh halini iyileştirir; haftalık hareket hedefine de doğrudan sayılır.",
                       veri: v)
            }
        }

        let son3 = Array(b.gunler.suffix(3))
        let yogunGun = { (g: Gun) -> Bool in
            (g.antrenman ?? []).contains { Double($0.nabiz ?? 0) >= Double(b.maks) * 0.75 }
        }
        if son3.count == 3, son3.allSatisfy(yogunGun) {
            t.ekle("ard-arda", .dikkat, .antrenman, "battery.25percent", 64,
                   baslik: "3 gündür yoğun antrenman",
                   metin: "Bugün ya da yarın dinlenme günü yap: hafif yürüyüş ve esneme yeterli.",
                   neden: "Kas ve sinir sistemi dinlenirken güçlenir; dinlenme günü olmadan yük birikir, performans düşer ve sakatlık riski artar.",
                   veri: [("Yoğun gün", "3"), ("Eşik", "maks. nabzın %75'i")])
        }

        guard b.saatVerisiVar else { return }
        let haftalik = b.son7.reduce(0) { top, g in top + (g.antrenman ?? []).reduce(0) { $0 + $1.dk } }
        let whoNeden = "Dünya Sağlık Örgütü yetişkinlere haftada 150–300 dakika orta ya da 75–150 dakika yüksek yoğunlukta hareket öneriyor; bu düzey kalp hastalığı, depresyon ve uyku sorunları riskini belirgin azaltıyor."
        let ters = Array(b.gunler.reversed())
        let sonAntrenman = ters.firstIndex { !($0.antrenman ?? []).isEmpty }
        let ilkSaatGunu = b.gunler.firstIndex { $0.uykuDk != nil || $0.nabizSeri != nil } ?? b.gunler.count
        let saatliGun = b.gunler.count - ilkSaatGunu

        if haftalik >= 150 {
            t.ekle("haftalik-tamam", .iyi, .antrenman, "medal.fill", 32,
                   baslik: "Haftalık egzersiz hedefi tamam: \(haftalik) dk",
                   metin: "Son 7 günde önerilen 150 dakika geçildi. Bundan sonrası bonus; toparlanmayı ihmal etme.",
                   neden: whoNeden,
                   veri: [("7 gün", "\(haftalik) dk"), ("Öneri", "150–300 dk")])
        } else if let i = sonAntrenman, i >= 4 {
            t.ekle("antrenman-yok", .bilgi, .antrenman, "figure.run", 35,
                   baslik: "\(i) gündür antrenman yok",
                   metin: "Bugün 25–30 dakikalık tempolu yürüyüş ya da hafif koşu yap; çalışma molasına iyi denk gelir.",
                   neden: whoNeden,
                   veri: [("Son antrenman", "\(i) gün önce"), ("7 günde", "\(haftalik) dk")])
        } else if sonAntrenman == nil, saatliGun >= 4 {
            t.ekle("antrenman-yok", .bilgi, .antrenman, "figure.run", 35,
                   baslik: "Saat bağlandığından beri antrenman yok",
                   metin: "Haftalık hedefe ilk adım olarak bugün 25–30 dakikalık tempolu yürüyüş yap; saatte 'Yürüyüş' antrenmanı başlatırsan burada sayılır.",
                   neden: whoNeden,
                   veri: [("Saatli gün", "\(saatliGun)"), ("7 günde", "\(haftalik) dk")])
        } else if b.saat >= 12 && bugunku.isEmpty {
            let kalan = 150 - haftalik
            t.ekle("haftalik-eksik", .bilgi, .antrenman, "target", 30,
                   baslik: "Haftalık egzersiz: \(haftalik)/150 dk",
                   metin: "Hedefe \(kalan) dakika kaldı; \(Int((Double(kalan) / 30).rounded(.up))) tane 30 dakikalık tempolu yürüyüş ya da koşu yeter.",
                   neden: whoNeden,
                   veri: [("7 gün", "\(haftalik) dk"), ("Kalan", "\(kalan) dk")])
        }
    }

    // MARK: Hiçbir kural tutmazsa

    private static func ozetKurali(_ b: Baglam, _ t: inout Toplayici) {
        let g = b.bugun
        var v: [(String, String)] = []
        if let a = g?.adim { v.append(("Adım", Bicim.sayi(a))) }
        if let m = g?.mesafeKm { v.append(("Mesafe", km(m))) }
        if let k = g?.aktifKcal { v.append(("Aktif kalori", "\(k) kcal")) }
        t.ekle("gun-ozeti", .bilgi, .genel, "list.bullet.rectangle.fill", 10,
               baslik: "Bugün şu ana kadar",
               metin: "Hareket, uyku ve kalp verilerinde dikkat çeken bir şey yok; gün dengeli gidiyor.",
               neden: "Öneriler senin kendi 30 günlük ortalamana göre hesaplanıyor; bir değer normalinden ayrıldığında burada nedeniyle birlikte görünür.",
               veri: v)
    }

    // MARK: Canlı nabız

    static func canli(_ c: CanliNabiz, depo: SaglikDeposu, simdi: Date = Date()) -> Oneri? {
        guard let bpm = c.bpm else { return nil }
        let maks = maksNabiz
        let dinlenme = depo.bugun?.dinlenme ?? depo.son30.compactMap(\.dinlenme).last ?? 60
        let oran = Double(bpm) / Double(maks)
        let yuzde = Int((oran * 100).rounded())
        let saat = Calendar.current.component(.hour, from: simdi)
        let sure = c.esikUstuSure
        let sureYazi = sure >= 60 ? "\(Int(sure / 60)) dk" : "\(Int(sure)) sn"
        let temel: [(String, String)] = [("Şu an", "\(bpm) bpm"), ("Dinlenme", "\(dinlenme) bpm"), ("Maksimumun", "%\(yuzde)")]

        if bpm < 40 {
            return yap("dusuk", .uyari, "heart.slash.fill", 100,
                       baslik: "Nabız çok düşük: \(bpm) bpm",
                       metin: "Önce saatin bileğe tam oturduğunu kontrol et; gevşek saat yanlış okur. Gerçekten düşükse ve baş dönmesi, bayılacak gibi olma ya da nefes darlığı varsa otur ve yardım iste; belirtiler sürerse 112'yi ara.",
                       neden: "Uyanıkken 40'ın altı, düzenli antrenman yapan sporcular dışında nadirdir; çoğu zaman sensörün yanlış okumasıdır.",
                       veri: temel)
        }
        if oran >= 0.92 {
            return yap("maks", .uyari, "exclamationmark.heart.fill", 100,
                       baslik: "Maksimuma çok yakın: \(bpm) bpm",
                       metin: "Tempoyu hemen düşür, yürüyerek soğu, su iç. Göğüs ağrısı, baskı hissi, baş dönmesi ya da düzensiz çarpıntı hissedersen dur ve 112'yi ara.",
                       neden: "Maksimum nabız yaşa göre 208 − 0,7 × yaş formülüyle tahmin edilir; senin için yaklaşık \(maks). Bu sınıra yakın uzun kalmak kalbi ve vücudu aşırı zorlar.",
                       veri: temel + [("Tahmini maks.", "\(maks) bpm")])
        }
        if let tp = toparlanma(c, maks: maks, simdi: simdi) { return tp }
        guard bpm >= c.esik else { return nil }

        if macBasinda {
            if saat < 5 {
                return yap("gece-canli", .dikkat, "moon.zzz.fill", 86,
                           baslik: "Gece \(Tarih.saat.string(from: simdi)), nabzın \(bpm)",
                           metin: "Yüksek nabızla uykuya dalmak zor. Ekranı kapat, ışığı kıs, 5 dakika 4-7-8 nefesi yap (4 saniye al, 7 tut, 8 saniyede ver), sonra yatağa geç.",
                           neden: "Uykuya geçiş için nabzın ve vücut ısısının düşmesi gerekir; gece geç saatteki uyarılma (ekran, kafein, kaygı) bunu geciktirir.",
                           veri: temel)
            }
            if bpm >= 130 && sure >= 300 {
                return yap("otur-cok", .uyari, "exclamationmark.heart.fill", 98,
                           baslik: "Otururken \(bpm) bpm, \(sureYazi) sürüyor",
                           metin: "Mac başında hareketsizken bu kadar yüksek nabız beklenmez. Çalışmayı bırak, 5 dakika uzan, yavaş nefes al (4 saniye al, 6 saniye ver), su iç. 15 dakikada inmezse ya da çarpıntı, göğüs ağrısı, nefes darlığı, baş dönmesi eşlik ediyorsa bir sağlık kuruluşuna başvur.",
                           neden: "Hareketsizken uzun süre yüksek kalan nabız beklenen bir durum değil; kafein ya da kaygı gibi zararsız sebepleri de olabilir, ama belirtilerle birlikteyse değerlendirilmesi gerekir.",
                           veri: temel + [("Süre", sureYazi)])
            }
            if let artis = c.son2DakikaArtis, artis >= 20 {
                return yap("ani-yukselis", .dikkat, "bolt.heart.fill", 84,
                           baslik: "Nabzın 2 dakikada \(artis) arttı",
                           metin: "Yerinden kalkmadan böyle bir sıçrama genelde ani bir stres anıdır: zor bir soru, kötü bir haber, bir bildirim. 1 dakika dur: 4 saniye nefes al, 6 saniyede ver.",
                           neden: "Ani stres, sempatik sinir sistemini ('savaş ya da kaç') saniyeler içinde devreye sokar. Nefesi yavaşlatmak bu tepkiyi söndürmenin en hızlı yolu.",
                           veri: temel + [("Artış", "+\(artis)")])
            }
            if bpm >= dinlenme + 40 {
                return yap("otur-yuksek", .dikkat, "heart.circle.fill", 85,
                           baslik: "Otururken nabzın \(bpm)",
                           metin: "Dinlenme nabzının \(bpm - dinlenme) üstündesin ve Mac başındasın. Sık sebepler: kahve, enerji içeceği, stres ya da sınav kaygısı, az uyku, susuzluk. Bir dakika dur: 4 saniye nefes al, 4 tut, 6 saniyede ver; 5 tur yap ve bir bardak su iç.",
                           neden: "Hareket yokken nabzın dinlenme değerinin çok üstüne çıkması stres hormonlarının (adrenalin) ya da uyarıcıların etkisidir. Uzun nefes vermek vagus sinirini uyarıp nabzı düşürür.",
                           veri: temel + [("Eşik üstü", sureYazi)])
            }
            return yap("otur-hafif", .bilgi, "heart.fill", 60,
                       baslik: "Nabız biraz yüksek: \(bpm)",
                       metin: "Otururken normalden biraz yüksek. Az önce merdiven çıktıysan ya da kahve içtiysen normal; omuzlarını gevşet, birkaç derin nefes al. Birkaç dakikada inmesi beklenir.",
                       neden: "Nabız gün içinde duruma göre değişir; birkaç dakikalık hafif yükselişler normaldir. Dikkat edilmesi gereken, hareketsizken uzun süre yüksek kalmasıdır.",
                       veri: temel)
        }

        // Mac başında değil: büyük ihtimalle hareket halinde
        let ad: String
        let metin: String
        let neden: String
        switch oran {
        case ..<0.6:
            ad = "Hafif tempo (bölge 1)"
            metin = "Isınma ve toparlanma temposu; rahatça konuşabilirsin, uzun süre devam edebilirsin."
            neden = "Bu tempo dolaşımı açar ve toparlanmayı hızlandırır; yorulmadan uzun süre sürdürülebilir."
        case ..<0.7:
            ad = "Yağ yakımı (bölge 2)"
            metin = "Dayanıklılığın en verimli geliştiği tempo. Burnundan nefes alıp konuşabiliyorsan doğru yerdesin; 30–45 dakika ideal."
            neden = "Bu bölgede vücut enerjiyi ağırlıklı olarak yağdan karşılar ve kalp-damar dayanıklılığı en verimli burada gelişir; kondisyon programlarının temeli."
        case ..<0.8:
            ad = "Kondisyon (bölge 3)"
            metin = "Orta-zor tempo, cümle kurmak zorlaşır. 20–30 dakika iyi; bittiğinde su iç."
            neden = "Aerobik kapasiteyi artırır ama yorgunluk da birikir; haftada birkaç kez yeterli."
        case ..<0.9:
            ad = "Eşik (bölge 4)"
            metin = "Zor tempo; 3–5 dakikalık aralıklarla yap ve aralarda nabzın 120'nin altına inene kadar yürü."
            neden = "Laktat eşiği çevresi: hız ve dayanıklılığı geliştirir ama uzun sürdürülemez ve 48 saate kadar toparlanma ister."
        default:
            ad = "Maksimum (bölge 5)"
            metin = "Çok kısa sürdürülebilir; 1 dakikayı geçirme, sonra mutlaka yavaşla."
            neden = "Maksimuma yakın tempo kısa sprintler içindir; uzun kalmak kalbi ve kasları aşırı zorlar."
        }
        return yap("hareket", oran >= 0.85 ? .dikkat : .bilgi, "figure.run", 70,
                   baslik: "\(ad): \(bpm) bpm", metin: metin, neden: neden,
                   veri: temel + [("Bölgede", sureYazi)])
    }

    private static func toparlanma(_ c: CanliNabiz, maks: Int, simdi: Date) -> Oneri? {
        guard let tepe = c.tepe, Double(tepe.bpm) >= Double(maks) * 0.7, let bpm = c.bpm else { return nil }
        let gecen = simdi.timeIntervalSince(tepe.tarih)
        if gecen >= 15 && gecen < 60 && bpm <= tepe.bpm - 5 {
            return yap("sogu", .bilgi, "figure.walk", 72,
                       baslik: "Soğuma: zirve \(tepe.bpm) bpm",
                       metin: "Aniden durma, 2–3 dakika yavaşça yürü. Bir dakika dolunca nabzının ne kadar düştüğünü burada göstereceğim.",
                       neden: "Egzersizden sonra yavaş yürümek kanın kalbe dönüşünü kolaylaştırır ve baş dönmesini önler. İlk dakikadaki nabız düşüşü, kalbin toparlanma gücünün iyi bir göstergesidir.",
                       veri: [("Zirve", "\(tepe.bpm) bpm"), ("Şu an", "\(bpm) bpm"), ("Geçen", "\(Int(gecen)) sn")])
        }
        guard gecen >= 60 && gecen <= 240, let v60 = c.deger(at: tepe.tarih.addingTimeInterval(60)) else { return nil }
        let dusus = tepe.bpm - v60
        guard dusus >= 8 else { return nil }
        let veri: [(String, String)] = [("Zirve", "\(tepe.bpm) bpm"), ("1 dk sonra", "\(v60) bpm"), ("Düşüş", "−\(dusus)")]
        let neden = "Egzersiz bittikten sonraki ilk dakikada nabzın en az 12 vuruş düşmesi normal kabul edilir; düşüş ne kadar hızlıysa kalbin toparlanması o kadar iyidir. Tek ölçüm teşhis yerine geçmez, eğilime bak."
        if dusus >= 20 {
            return yap("toparlanma", .iyi, "heart.circle.fill", 74,
                       baslik: "Toparlanma çok iyi: 1 dakikada −\(dusus)",
                       metin: "Kalbin yükten hızla çıkıyor; bu iyi bir kondisyon işareti. Su iç ve esnemeyle bitir.",
                       neden: neden, veri: veri)
        }
        if dusus >= 12 {
            return yap("toparlanma", .bilgi, "heart.circle", 74,
                       baslik: "Normal toparlanma: 1 dakikada −\(dusus)",
                       metin: "Beklenen aralıkta. Düzenli antrenmanla bu düşüş haftalar içinde artar.",
                       neden: neden, veri: veri)
        }
        return yap("toparlanma", .dikkat, "heart.circle", 76,
                   baslik: "Toparlanma yavaş: 1 dakikada −\(dusus)",
                   metin: "Yürüyerek soğumaya devam et ve su iç; yorgunluk, sıcak ve susuzluk toparlanmayı yavaşlatır. Birkaç antrenmanda üst üste böyle çıkarsa bir doktora danış.",
                   neden: neden, veri: veri)
    }

    private static func yap(_ id: String, _ tur: Oneri.Tur, _ simge: String, _ oncelik: Int,
                            baslik: String, metin: String, neden: String, veri: [(String, String)]) -> Oneri {
        Oneri(id: id, tur: tur, konu: .simdi, simge: simge, baslik: baslik, metin: metin,
              neden: neden, veri: veri, oncelik: oncelik)
    }

    // MARK: Mac başında mı?

    static var bosSure: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    // Son 2 dakikada klavye ya da fare kullanıldıysa Mac başında oturuyor say.
    static var macBasinda: Bool { bosSure < 120 }
}

// Kesintisiz Mac başı süresi: 5 dakikadan uzun boşluk mola sayılır.
@MainActor
final class MasaBasi: ObservableObject {
    @Published private(set) var kesintisizDk = 0
    private var bas: Date?
    private var zamanlayici: Timer?

    init() {
        guncelle()
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.guncelle() }
        }
    }

    private func guncelle() {
        let bos = Ozetleyici.bosSure
        if bos >= 300 {
            bas = nil
        } else if bos < 120, bas == nil {
            bas = Date()
        }
        let yeni = bas.map { Int(Date().timeIntervalSince($0) / 60) } ?? 0
        if yeni != kesintisizDk { kesintisizDk = yeni }
    }
}

// MARK: Görünümler

struct VeriCipleri: View {
    let veri: [(String, String)]
    let renk: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(Array(veri.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 1) {
                    Text(c.1)
                        .font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Text(c.0).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(renk.opacity(0.11)))
            }
        }
    }
}

struct NedenKutusu: View {
    let neden: String
    let renk: Color

    var body: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 10))
                .foregroundStyle(renk)
                .padding(.top, 1)
            Text(neden)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct OneriSatiri: View {
    let oneri: Oneri
    @State private var acik: Bool
    @State private var uzerinde = false

    init(oneri: Oneri, baslangicAcik: Bool = false) {
        self.oneri = oneri
        _acik = State(initialValue: baslangicAcik)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: oneri.simge)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(oneri.renk)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(oneri.renk.opacity(0.16)))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(oneri.baslik).font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(acik ? 180 : 0))
                    }
                    Text(oneri.metin)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if acik {
                VStack(alignment: .leading, spacing: 8) {
                    if !oneri.veri.isEmpty { VeriCipleri(veri: oneri.veri, renk: oneri.renk) }
                    NedenKutusu(neden: oneri.neden, renk: oneri.renk)
                }
                .padding(.leading, 34)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(uzerinde ? 0.05 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { withAnimation(.smooth(duration: 0.25)) { acik.toggle() } }
        .onHover { uzerinde = $0 }
    }
}

struct DurumKarti: View {
    @ObservedObject var depo: SaglikDeposu
    var masaDk = 0
    @State private var hepsi = false

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            icerik(Ozetleyici.gunluk(depo: depo, simdi: ctx.date, masaDk: masaDk))
        }
    }

    func icerik(_ d: GunDurumu) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: d.simge)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(d.renk.gradient))
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.baslik).font(.system(size: 15, weight: .bold, design: .rounded))
                    Text(d.altBaslik).font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 4)

            if hepsi {
                ForEach(Oneri.Konu.allCases, id: \.self) { k in
                    let grup = d.oneriler.filter { $0.konu == k }
                    if !grup.isEmpty {
                        Text(k.ad.uppercased(with: Locale(identifier: "tr_TR")))
                            .font(.system(size: 9, weight: .heavy)).foregroundStyle(.tertiary)
                            .padding(.top, 6).padding(.leading, 7)
                        ForEach(grup) { o in OneriSatiri(oneri: o) }
                    }
                }
            } else {
                ForEach(Array(d.oneriler.prefix(3).enumerated()), id: \.element.id) { i, o in
                    OneriSatiri(oneri: o, baslangicAcik: i == 0)
                }
            }

            HStack {
                if d.oneriler.count > 3 {
                    Button(hepsi ? "Daha az göster" : "\(d.oneriler.count - 3) öneri daha · konulara göre") {
                        withAnimation(.smooth(duration: 0.25)) { hepsi.toggle() }
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(d.renk)
                }
                Spacer()
                Text("Ayrıntı için öneriye dokun").font(.system(size: 9)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            Text("Genel bilgi amaçlıdır, tıbbi tavsiye değildir.")
                .font(.system(size: 9)).foregroundStyle(.tertiary)
                .padding(.horizontal, 7)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .camKart(vurgulu: false)
    }
}

struct MasaliDurumKarti: View {
    @ObservedObject var depo: SaglikDeposu
    @ObservedObject var masa: MasaBasi

    var body: some View {
        DurumKarti(depo: depo, masaDk: masa.kesintisizDk)
    }
}

struct CanliUyariKarti: View {
    @ObservedObject var canli: CanliNabiz
    @ObservedObject var depo: SaglikDeposu

    var body: some View {
        if let o = Ozetleyici.canli(canli, depo: depo) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: o.simge)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(o.renk.gradient))
                        .symbolEffect(.pulse, options: .repeating)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("CANLI NABIZ").font(.system(size: 9, weight: .heavy)).foregroundStyle(o.renk)
                        Text(o.baslik).font(.system(size: 13, weight: .bold, design: .rounded))
                        Text(o.metin).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    VeriCipleri(veri: o.veri, renk: o.renk)
                    NedenKutusu(neden: o.neden, renk: o.renk)
                }
                .padding(.leading, 44)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(o.renk.opacity(0.14)))
            .camKart(vurgulu: true)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
