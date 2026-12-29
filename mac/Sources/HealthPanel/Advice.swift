import AppKit
import CoreGraphics
import SwiftUI

// Generates rule-based tips from daily data and live heart rate.
// Each tip includes the supporting numbers (veri) and a short rationale (neden).
// General health information; does not diagnose and is not medical advice.

struct Oneri: Identifiable {
    enum Tur { case iyi, bilgi, dikkat, uyari }

    enum Konu: Int, CaseIterable, Hashable {
        case simdi, uyku, hareket, kalp, antrenman, genel

        var ad: String {
            switch self {
            case .simdi: return L("Şimdi", "Now")
            case .uyku: return L("Uyku", "Sleep")
            case .hareket: return L("Hareket", "Movement")
            case .kalp: return L("Kalp ve toparlanma", "Heart & recovery")
            case .antrenman: return L("Antrenman", "Workout")
            case .genel: return L("Genel", "General")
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
    static let yas = Ayar.simdi.age ?? 30
    static var maksNabiz: Int { Int(208 - 0.7 * Double(yas)) }

    // MARK: Daily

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
        let sayilar = L("\(sirali.count) öneri", "\(sirali.count) tips") + (dikkat > 0 ? L(" · \(dikkat) dikkat", " · \(dikkat) to watch") : "") + (iyi > 0 ? L(" · \(iyi) iyi haber", " · \(iyi) good news") : "")
        if uyari {
            return GunDurumu(baslik: L("Dikkat etmen gereken bir şey var", "Something needs your attention"), altBaslik: sayilar,
                             simge: "exclamationmark.triangle.fill", renk: Renk.kalp, oneriler: sirali)
        }
        if dikkat >= 3 {
            return GunDurumu(baslik: L("Toparlanma günü", "Recovery day"), altBaslik: L("Bugün kendini zorlama · ", "Take it easy today · ") + sayilar,
                             simge: "leaf.fill", renk: Renk.kalori, oneriler: sirali)
        }
        if dikkat >= 1 {
            return GunDurumu(baslik: L("Fena değil, birkaç düzeltme", "Not bad, a few tweaks"), altBaslik: sayilar,
                             simge: "hand.thumbsup.fill", renk: Renk.oksijen, oneriler: sirali)
        }
        if iyi >= 1 {
            return GunDurumu(baslik: L("Güzel gidiyorsun", "You're doing great"), altBaslik: L("Bu tempoyu koru · ", "Keep up the pace · ") + sayilar,
                             simge: "sparkles", renk: Renk.adim, oneriler: sirali)
        }
        return GunDurumu(baslik: L("Gün yeni başlıyor", "The day is just starting"), altBaslik: sayilar,
                         simge: "sun.max.fill", renk: Renk.oksijen, oneriler: sirali)
    }

    // MARK: Helpers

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

    // Since bedtimes can pass midnight, hours below 12 are shifted by +24 for sorting.
    static func yatisSaati(_ g: Gun) -> Double? {
        guard let d = Tarih.coz(g.uykuBas) else { return nil }
        let h = saatDegeri(d)
        return h < 12 ? h + 24 : h
    }

    static func km(_ x: Double) -> String {
        String(format: "%.1f km", x).ondalik
    }

    private static func dinlenmeTabani(_ b: Baglam) -> Int {
        if let d = b.bugun?.dinlenme { return d }
        if let o = ort(b.gecmis.compactMap(\.dinlenme)) { return Int(o) }
        if let m = b.bugun?.nabizMin { return m + 5 }
        return 60
    }

    // MARK: Now

    private static func simdiKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let dk = b.masaDk
        let simdiYazi = Tarih.saat.string(from: b.simdi)

        if b.saat < 5 && macBasinda {
            t.ekle("gece-ekran", .dikkat, .simdi, "moon.haze.fill", 88,
                   baslik: L("Saat \(simdiYazi), hâlâ ekran başındasın", "It's \(simdiYazi), and you're still at your screen"),
                   metin: L("Yarın verimli olmak istiyorsan şimdi bırakmak en iyisi. Parlaklığı en aza indir, yarım kalan işi tek cümleyle not al ve 15 dakika içinde yatağa geç.", "If you want to be productive tomorrow, stopping now is best. Turn brightness all the way down, jot down what's left in one sentence, and head to bed within 15 minutes."),
                   neden: L("Gece ekran ışığı ve zihinsel uyarılma, uyku hormonu melatoninin salgılanmasını geciktirir. Gece kazanılan saat genelde ertesi gün dikkat kaybı olarak geri ödenir.", "Late-night screen light and mental stimulation delay the release of melatonin, the sleep hormone. An extra hour awake at night usually costs you focus the next day."),
                   veri: [(L("Saat", "Time"), simdiYazi), (L("Kesintisiz ekran", "Continuous screen"), dk > 0 ? L("\(dk) dk", "\(dk) min") : L("az önce", "just now"))])
        }

        if dk >= 50 {
            t.ekle("masa-uzun", .dikkat, .simdi, "figure.stand", 78,
                   baslik: L("\(dk) dakikadır aralıksız Mac başındasın", "You've been at your Mac for \(dk) minutes straight"),
                   metin: L("5 dakika kalk: su doldur, pencereden uzağa bak, omuzlarını ve bileklerini çevir. Döndüğünde odaklanman tazelenmiş olur.", "Step away for 5 minutes: grab water, look out a window, and roll your shoulders and wrists. You'll come back with fresher focus."),
                   neden: L("Kesintisiz 45–60 dakika çalışmadan sonra dikkat belirgin düşer, kısa bir mola performansı geri getirir. Uzun oturuşu bölmek dolaşım ve kan şekeri için de iyidir.", "Focus drops noticeably after 45–60 minutes of uninterrupted work, and a short break restores performance. Breaking up long sitting is also good for circulation and blood sugar."),
                   veri: [(L("Kesintisiz", "Continuous"), L("\(dk) dk", "\(dk) min")), (L("Önerilen blok", "Suggested block"), L("45–50 dk", "45–50 min")), (L("Mola", "Break"), L("5–10 dk", "5–10 min"))])
        } else if dk >= 20 {
            t.ekle("goz", .bilgi, .simdi, "eye.fill", 44,
                   baslik: L("Gözlerini dinlendir: 20-20-20", "Rest your eyes: 20-20-20"),
                   metin: L("20 saniye boyunca 6 metre kadar uzağa bak ve birkaç kez bilinçli göz kırp. Yazı küçükse ekranı biraz büyüt.", "Look about 6 meters away for 20 seconds and blink deliberately a few times. If the text is small, zoom in a bit."),
                   neden: L("Ekrana bakarken göz kırpma belirgin azalır, yakına odaklanan göz kasları yorulur. 20 dakikada bir 20 saniye uzağa bakmak dijital göz yorgunluğunu azaltır.", "Blinking drops noticeably while looking at a screen, tiring the eye muscles focused up close. Looking into the distance for 20 seconds every 20 minutes helps ease digital eye strain."),
                   veri: [(L("Kesintisiz", "Continuous"), L("\(dk) dk", "\(dk) min")), (L("Sıradaki mola", "Next break"), L("\(max(50 - dk, 0)) dk sonra", "in \(max(50 - dk, 0)) min"))])
        }

        if b.saat >= 22 || (b.saat == 21 && b.dakika >= 30) {
            let kalkislar = b.son7.compactMap { g -> Double? in Tarih.coz(g.uykuBit).map(saatDegeri) }.sorted()
            let kalkis = kalkislar.count >= 3 ? kalkislar[kalkislar.count / 2] : 7.5
            var yatis = kalkis - Double(b.uykuHedefi) / 60
            if yatis < 0 { yatis += 24 }
            let simdiH = Double(b.saat) + Double(b.dakika) / 60
            let gecti = (simdiH < 12 ? simdiH + 24 : simdiH) > (yatis < 12 ? yatis + 24 : yatis)
            t.ekle("yatis", gecti ? .dikkat : .bilgi, .simdi, "bed.double.fill", gecti ? 80 : 58,
                   baslik: gecti ? L("Yatış saatin geçti: \(saatYazi(yatis))", "You're past your bedtime: \(saatYazi(yatis))") : L("Bu geceki yatış saatin: \(saatYazi(yatis))", "Tonight's bedtime: \(saatYazi(yatis))"),
                   metin: L("Ortalama kalkış saatin \(saatYazi(kalkis)); \(Bicim.sure(b.uykuHedefi)) uyku için bu saatte yatakta olman gerekiyor. Son yarım saati ekransız geçir, ışıkları kıs.", "Your average wake-up is \(saatYazi(kalkis)); you need to be in bed by this time to get \(Bicim.sure(b.uykuHedefi)) of sleep. Spend the last half hour screen-free and dim the lights."),
                   neden: L("Melatonin karanlıkta salgılanmaya başlar, ekran ışığı bunu geciktirir. Her gece aynı saatte yatmak uykuya dalmayı hızlandırır ve sabah kalkmayı kolaylaştırır.", "Melatonin starts releasing in the dark, and screen light delays it. Going to bed at the same time each night helps you fall asleep faster and wake up more easily."),
                   veri: [(L("Ortalama kalkış", "Average wake-up"), saatYazi(kalkis)), (L("Uyku hedefi", "Sleep goal"), Bicim.sure(b.uykuHedefi)), (L("Yatış", "Bedtime"), saatYazi(yatis))])
        }

        if (13..<17).contains(b.saat), let uyku = b.bugun?.uykuDk, uyku < b.uykuHedefi - 30 {
            t.ekle("ogleden-sonra", .bilgi, .simdi, "cup.and.saucer.fill", 52,
                   baslik: L("Öğleden sonra düşüşüne hazırlıklı ol", "Watch out for an afternoon dip"),
                   metin: L("Az uyuduğun günlerde 14–16 arası enerji düşer. Kahve yerine 10 dakikalık yürüyüş ya da 15:00'ten önce 15–20 dakikalık şekerleme dene.", "On short-sleep days, energy dips between 14:00 and 16:00. Try a 10-minute walk instead of coffee, or a 15–20 minute nap before 15:00."),
                   neden: L("Vücut saatinde öğleden sonra doğal bir uyanıklık düşüşü var, uyku açığı bunu büyütür. 14:00'ten sonra alınan kafein gece uykusunu kısaltıp ertesi günü de etkiler.", "Your body clock has a natural dip in alertness in the afternoon, and a sleep shortfall makes it bigger. Caffeine after 14:00 cuts into nighttime sleep and affects the next day too."),
                   veri: [(L("Bu gece uyku", "Last night's sleep"), Bicim.sure(uyku)), (L("Hedef", "Goal"), Bicim.sure(b.uykuHedefi))])
        }

        if (7..<11).contains(b.saat), let adim = b.bugun?.adim, adim < 1500 {
            var v: [(String, String)] = [(L("Şu ana kadar", "So far"), L("\(Bicim.sayi(adim)) adım", "\(Bicim.sayi(adim)) steps"))]
            if let k = Tarih.coz(b.bugun?.uykuBit) { v.insert((L("Kalkış", "Wake-up"), Tarih.saat.string(from: k)), at: 0) }
            t.ekle("sabah-isik", .bilgi, .simdi, "sun.max.fill", 32,
                   baslik: L("Güne gün ışığıyla başla", "Start the day with daylight"),
                   metin: L("10–15 dakikalık bir dış yürüyüş yap; bulutlu havada bile dışarıdaki ışık iç mekândan kat kat güçlü. Kahvaltıyı pencere kenarında yapmak da işe yarar.", "Take a 10–15 minute walk outside; even on cloudy days, outdoor light is many times stronger than indoor light. Eating breakfast by a window helps too."),
                   neden: L("Sabah gün ışığı vücut saatini öne çekerek akşam uykunun vaktinde gelmesini sağlar; uyanıklığı ve ruh halini de destekler.", "Morning daylight shifts your body clock earlier so sleepiness arrives on time at night; it also supports alertness and mood."),
                   veri: v)
        }

        // Tomorrow morning's weather (commute hours)
        if b.saat >= 17, let y = HavaDurumu.shared.yarinSabah {
            let tahmin: [(String, String)] = [(L("Yarın 07–09", "Tomorrow 07–09"), "\(Int(y.sicaklik.rounded()))°"), (L("Yağış olasılığı", "Rain chance"), L("%\(y.yagis)", "\(y.yagis)%")), (L("Durum", "Condition"), HavaDurumu.ad(y.kod))]
            if y.yagis >= 50 {
                t.ekle("hava-yagmur", .bilgi, .simdi, "umbrella.fill", 50,
                       baslik: L("Yarın sabah yağış bekleniyor: %\(y.yagis)", "Rain expected tomorrow morning: \(y.yagis)%"),
                       metin: L("Şemsiyeyi ve su geçirmeyen bir şeyi bu akşamdan çantana koy; yolda ıslanmazsın.", "Pack an umbrella and something waterproof tonight so you stay dry on the way."),
                       neden: L("Tahmin Open-Meteo'dan, ayarladığın şehir için yarın 07:00–09:00 arasındaki en yüksek yağış olasılığı. %50 ve üstünde yağmura denk gelme ihtimalin yüksek.", "Forecast from Open-Meteo: the highest rain chance between 07:00 and 09:00 tomorrow for your selected city. At 50% or higher, you're likely to run into rain."),
                       veri: tahmin)
            } else if y.sicaklik <= 2 {
                t.ekle("hava-soguk", .bilgi, .simdi, "thermometer.snowflake", 48,
                       baslik: L("Yarın sabah \(Int(y.sicaklik.rounded()))°, buzlanma olabilir", "\(Int(y.sicaklik.rounded()))° tomorrow morning, watch for ice"),
                       metin: L("Kat kat giyin, eldiven ve bere al; kaldırımlarda buzlanmaya dikkat et.", "Dress in layers and bring gloves and a beanie; watch for icy sidewalks."),
                       neden: L("Sıfıra yakın sıcaklıkta nemli yüzeyler sabah saatlerinde donar. İnce katmanlar tek kalın montan daha iyi ısıtır çünkü aralarında hava hapsolur.", "Near freezing, damp surfaces can ice over in the morning. Thin layers keep you warmer than a single heavy coat because they trap air between them."),
                       veri: tahmin)
            }
        }

    }

    // MARK: Sleep

    private static func uykuKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let hedef = b.uykuHedefi
        let sureler7 = b.son7.compactMap(\.uykuDk)

        if let g = b.bugun, let dk = g.uykuDk {
            let fark = dk - hedef
            var v: [(String, String)] = [(L("Bu gece", "Tonight"), Bicim.sure(dk)), (L("Hedef", "Goal"), Bicim.sure(hedef))]
            if sureler7.count >= 3, let o = ort(sureler7) { v.append((L("7 gece ort.", "7-night avg."), Bicim.sure(Int(o)))) }
            if let b0 = Tarih.coz(g.uykuBas), let b1 = Tarih.coz(g.uykuBit) {
                v.append((L("Yatış", "Bedtime"), Tarih.saat.string(from: b0)))
                v.append((L("Kalkış", "Wake-up"), Tarih.saat.string(from: b1)))
            }

            if fark <= -90 {
                t.ekle("uyku-az", .dikkat, .uyku, "moon.zzz.fill", 90,
                       baslik: L("Uykun \(Bicim.sure(-fark)) eksik kaldı", "You fell \(Bicim.sure(-fark)) short on sleep"),
                       metin: L("Öğleden sonra 15:00'ten önce 20 dakikalık şekerleme ve bu akşam bir saat erken yatmak açığı toparlar. 14:00'ten sonra kahve, çay ve enerji içeceğini bırak.", "A 20-minute nap before 15:00 and going to bed an hour earlier tonight will help make up the gap. Skip coffee, tea, and energy drinks after 14:00."),
                       neden: L("Uyku eksikliği ertesi gün dikkati, tepki süresini ve öğrenilenin hafızaya yerleşmesini doğrudan düşürür. Kafeinin vücuttan yarı yarıya atılması ~5 saat sürer; yatmadan 6 saat önce alınan kafein bile uykuyu kısaltabilir.", "Sleep deprivation directly lowers next-day focus, reaction time, and memory consolidation. Caffeine takes ~5 hours to clear halfway from your body; even caffeine 6 hours before bed can shorten sleep."),
                       veri: v)
            } else if fark < -30 {
                t.ekle("uyku-biraz", .bilgi, .uyku, "moon.fill", 40,
                       baslik: L("Uykun hedefe yakın: \(Bicim.sure(dk))", "Close to your sleep goal: \(Bicim.sure(dk))"),
                       metin: L("Hedefe \(Bicim.sure(-fark)) kaldı. Bu akşam yarım saat erken yatman açığı kapatır; sabah kalkış saatini değiştirme.", "You're \(Bicim.sure(-fark)) short of your goal. Going to bed half an hour earlier tonight closes the gap; keep your morning wake-up time the same."),
                       neden: L("20–25 yaş için önerilen uyku 7–9 saat. Küçük açıklar fark edilmeden birikir; düzeltmenin en kolay yolu kalkışı sabit tutup yatışı öne çekmek.", "Recommended sleep for ages 20–25 is 7–9 hours. Small shortfalls add up quietly; the easiest fix is keeping wake-up fixed and moving bedtime earlier."),
                       veri: v)
            } else if fark > 150 {
                t.ekle("uyku-cok", .bilgi, .uyku, "zzz", 38,
                       baslik: L("Uzun uyudun: \(Bicim.sure(dk))", "Long sleep: \(Bicim.sure(dk))"),
                       metin: L("Vücudun büyük ihtimalle birikmiş uyku borcunu kapattı. Uyanınca 10–15 dakika gün ışığına çık, bugün şekerleme yapma ki bu gece vaktinde uykun gelsin.", "Your body likely paid off built-up sleep debt. Get 10–15 minutes of daylight after waking, and skip naps today so you feel sleepy on time tonight."),
                       neden: L("Tek seferlik uzun uyku zararsızdır, önceki gecelerin açığını kapatır. Sürekli 10 saati geçiyorsa yorgunluk, hastalık ya da ruh hali düşüklüğünün işareti olabilir.", "An occasional long sleep is harmless and covers earlier shortfalls. Consistently sleeping past 10 hours can signal fatigue, illness, or low mood."),
                       veri: v)
            } else {
                t.ekle("uyku-iyi", .iyi, .uyku, "moon.stars.fill", 30,
                       baslik: L("İyi uyudun: \(Bicim.sure(dk))", "You slept well: \(Bicim.sure(dk))"),
                       metin: L("Hedef karşılandı. Dikkat ve hafıza için en verimli gün bugün: en zor konuyu günün ilk yarısına koy, tekrarları akşama bırak.", "Goal met. Today is primed for focus and memory: tackle the hardest topic in the first half of the day and save review for the evening."),
                       neden: L("Hafıza pekiştirme uykuda gerçekleşir; iyi uyunan bir geceden sonraki gün yeni bilgi öğrenme kapasitesi en yüksek seviyededir.", "Memory consolidation happens during sleep; after a good night, your capacity to learn new material is at its peak."),
                       veri: v)
            }

            if let evre = g.uykuEvre, !evre.isEmpty {
                let toplam = max(evre.values.reduce(0, +), 1)
                let derin = evre["derin"] ?? 0
                let rem = evre["REM"] ?? 0
                let uyanik = (evre["uyanık"] ?? 0) + (evre["yatakta uyanık"] ?? 0)
                let dY = derin * 100 / toplam
                let rY = rem * 100 / toplam
                let derinNeden = L("Derin uyku (N3) vücudun onarımı, bağışıklık ve büyüme hormonu salgısı için en önemli evre; yetişkinlerde kabaca %13–23 arası. Bilek saatleri evreleri yaklaşık tahmin eder, tek geceye değil birkaç günlük eğilime bak.", "Deep sleep (N3) is the key stage for physical repair, immunity, and growth hormone release; roughly 13–23% in adults. Wrist wearables only estimate stages, so look at multi-day trends rather than one night.")
                if derin > 0 && dY < 13 {
                    t.ekle("derin-az", .bilgi, .uyku, "bed.double.fill", 45,
                           baslik: L("Derin uyku az: %\(dY)", "Low deep sleep: \(dY)%"),
                           metin: L("Yatmadan önceki bir saatte ekranı kıs, ağır yemek yeme, odayı serin tut (18–20 °C). Yatmaya bir saatten az kala yapılan yoğun spor da uykuya geçişi zorlaştırabilir.", "Dim screens in the hour before bed, avoid heavy meals, and keep the room cool (18–20 °C). Intense exercise less than an hour before bed can also make it harder to fall asleep."),
                           neden: derinNeden,
                           veri: [(L("Derin", "Deep"), Bicim.sure(derin)), (L("Oran", "Share"), L("%\(dY)", "\(dY)%")), (L("Beklenen", "Expected"), L("%13–23", "13–23%"))])
                } else if dY >= 20 {
                    t.ekle("derin-iyi", .iyi, .uyku, "bolt.heart.fill", 26,
                           baslik: L("Derin uykun güçlü: %\(dY)", "Strong deep sleep: \(dY)%"),
                           metin: L("Vücudun fiziksel olarak iyi toparlanmış. Antrenman ya da yoğun bir gün için uygun.", "Your body is well recovered physically. A good day for a workout or a demanding schedule."),
                           neden: derinNeden,
                           veri: [(L("Derin", "Deep"), Bicim.sure(derin)), (L("Oran", "Share"), L("%\(dY)", "\(dY)%"))])
                }
                let remNeden = L("REM evresi öğrenilen bilgilerin ve duyguların işlenmesinde rol oynar. Yetişkinlerde uykunun yaklaşık %20–25'i REM'dir ve çoğu gecenin son saatlerinde gelir.", "The REM stage helps process new information and emotions. It makes up about 20–25% of adult sleep, mostly in the final hours of the night.")
                if rem > 0 && rY < 15 {
                    t.ekle("rem-az", .bilgi, .uyku, "brain.head.profile", 43,
                           baslik: L("REM uykusu az: %\(rY)", "Low REM sleep: \(rY)%"),
                           metin: L("Erken kesilen uyku en çok REM'den çalar. Kalkış saatini sabit tut, uykuyu sabahtan değil akşamdan uzat.", "Cutting sleep short takes the biggest bite out of REM. Keep your wake-up time steady and extend sleep at night instead of in the morning."),
                           neden: remNeden,
                           veri: [("REM", Bicim.sure(rem)), (L("Oran", "Share"), L("%\(rY)", "\(rY)%")), (L("Beklenen", "Expected"), L("%20–25", "20–25%"))])
                } else if rY >= 22 {
                    t.ekle("rem-iyi", .iyi, .uyku, "brain.head.profile", 24,
                           baslik: L("REM bol: %\(rY)", "Plenty of REM sleep: \(rY)%"),
                           metin: L("Dün öğrendiklerinin pekişmesi için iyi bir gece. Bugün dünkü konuyu kısa bir tekrarla bağlarsan kalıcılığı artar.", "A great night for cementing what you learned yesterday. A quick review today will help it stick even better."),
                           neden: remNeden,
                           veri: [("REM", Bicim.sure(rem)), (L("Oran", "Share"), L("%\(rY)", "\(rY)%"))])
                }
                if uyanik >= 35 {
                    t.ekle("uyanik", .bilgi, .uyku, "eye.fill", 42,
                           baslik: L("Gece \(Bicim.sure(uyanik)) uyanık geçti", "Awake for \(Bicim.sure(uyanik)) overnight"),
                           metin: L("Akşam geç saatte sıvıyı ve kafeini azalt, uyanınca telefona bakma. Gürültü ya da ışık varsa kulak tıkacı ve göz bandı işe yarar.", "Ease up on fluids and caffeine late in the evening, and avoid checking your phone if you wake up. Earplugs and a sleep mask help if noise or light wakes you."),
                           neden: L("Bölünen uyku, toplam süre aynı olsa bile daha az dinlendirir; her uyanış uyku döngüsünü bölüp derin uykuyu azaltır.", "Fragmented sleep is less restorative even at the same total duration; each awakening breaks a sleep cycle and reduces deep sleep."),
                           veri: [(L("Uyanık", "Awake"), Bicim.sure(uyanik)), (L("Uykunun", "Of sleep"), L("%\(uyanik * 100 / toplam)", "\(uyanik * 100 / toplam)%"))])
                }
            }

            if let y = yatisSaati(g), y >= 26 {
                t.ekle("gec-yatis", .dikkat, .uyku, "moon.haze.fill", 62,
                       baslik: L("Dün geceki yatış saatin: \(saatYazi(y))", "Last night's bedtime: \(saatYazi(y))"),
                       metin: L("Bu akşam yatışı 15'er dakika öne çek; 3–4 gecede düzene girer. Sabah kalkar kalkmaz gün ışığı almak bu kaymayı hızlandırır.", "Move bedtime earlier by 15 minutes a night; it'll settle in 3–4 nights. Daylight right after waking speeds up the shift."),
                       neden: L("Vücut saati günde en fazla yaklaşık bir saat kaydırılabilir. Geç yatıp ders için erken kalkmak, kronik uyku borcunun en sık sebebi.", "Your body clock can only shift about an hour per day. Going to bed late and waking early for class is the most common cause of chronic sleep debt."),
                       veri: [(L("Yatış", "Bedtime"), saatYazi(y)), (L("Önerilen", "Recommended"), L("en geç 00:30", "by 00:30"))])
            }
        }

        // Consecutive short nights and weekly sleep debt
        var seri = 0
        for g in b.gunler.reversed() {
            guard let dk = g.uykuDk, dk < 360 else { break }
            seri += 1
        }
        if seri >= 3 {
            let sonlar = Array(b.gunler.suffix(seri)).compactMap(\.uykuDk)
            t.ekle("uyku-seri", .dikkat, .uyku, "exclamationmark.triangle.fill", 92,
                   baslik: L("\(seri) gecedir 6 saatin altındasın", "Under 6 hours for \(seri) nights"),
                   metin: L("Bu gece hedefini tam uyumayı öncelik yap: çalışmayı erken bitir, telefonu yataktan uzak tut. Kısa uykulu günlerde yeni ve zor konu yerine tekrar yap.", "Make a full night of sleep your priority tonight: wrap up studying early and keep your phone away from the bed. On short-sleep days, review instead of tackling tough new material."),
                   neden: L("Araştırmalarda iki hafta boyunca gecede 6 saat uyuyanların dikkat performansı 1–2 gece hiç uyumamış gibi düştü; üstelik kendileri bu düşüşü fark etmedi.", "In studies, people sleeping 6 hours a night for two weeks saw focus drop like pulling 1–2 all-nighters—without noticing the decline themselves."),
                   veri: [(L("Art arda", "Streak"), L("\(seri) gece", "\(seri) nights")), (L("Ortalama", "Average"), Bicim.sure(Int(ort(sonlar) ?? 0))), (L("Hedef", "Goal"), Bicim.sure(hedef))])
        } else if sureler7.count >= 4 {
            let borc = sureler7.reduce(0) { $0 + max(hedef - $1, 0) }
            if borc >= 300 {
                t.ekle("uyku-borcu", .dikkat, .uyku, "hourglass", 66,
                       baslik: L("Haftalık uyku borcu: \(Bicim.sure(borc))", "Weekly sleep debt: \(Bicim.sure(borc))"),
                       metin: L("Bunu tek gecede kapatmaya çalışma; önümüzdeki 4–5 gece her gece 45–60 dakika erken yat. Hafta sonu öğlene kadar uyumak ritmi bozar.", "Don't try to pay this back in one night; go to bed 45–60 minutes earlier for the next 4–5 nights. Sleeping until noon on weekends throws off your rhythm."),
                       neden: L("Uyku borcu birikir ve tek uzun uyku dikkat kaybını tamamen geri getirmez. Borcu birkaç geceye yayarak ödemek vücut saatini bozmadan toparlar.", "Sleep debt adds up, and one long night doesn't fully restore focus. Spreading repayment across several nights helps you recover without disrupting your body clock."),
                       veri: [(L("7 gecede açık", "7-night shortfall"), Bicim.sure(borc)), (L("Gece başına", "Per night"), Bicim.sure(borc / sureler7.count)), (L("Ölçülen gece", "Nights logged"), "\(sureler7.count)")])
            }
        }

        // Bedtime consistency
        let yatislar = b.son7.compactMap(yatisSaati)
        if yatislar.count >= 4, let enGec = yatislar.max(), let enErken = yatislar.min() {
            let aralik = enGec - enErken
            if aralik >= 2 {
                t.ekle("duzensiz", .dikkat, .uyku, "clock.arrow.2.circlepath", 55,
                       baslik: L("Yatış saatin \(Bicim.sure(Int(aralik * 60))) oynuyor", "Your bedtime shifts by \(Bicim.sure(Int(aralik * 60)))"),
                       metin: L("Her gece aynı saatte (±30 dk) yatmayı dene; en kolay yol kalkış saatini sabitlemek.", "Try going to bed around the same time each night (±30 min); the easiest way is to keep your wake-up time steady."),
                       neden: L("Vücut saati düzenden beslenir; yatış saati her gün değişince kısa uykudan bile fazla yorgunluk yapar. Sabit saatler uykuya dalmayı da hızlandırır.", "Your body clock thrives on routine; a shifting bedtime can cause even more fatigue than short sleep. Consistent hours also help you fall asleep faster."),
                       veri: [(L("En erken", "Earliest"), saatYazi(enErken)), (L("En geç", "Latest"), saatYazi(enGec)), (L("Gece", "Nights"), "\(yatislar.count)")])
            } else if yatislar.count >= 5 && aralik <= 0.75 {
                t.ekle("tutarli", .iyi, .uyku, "checkmark.seal.fill", 28,
                       baslik: L("Uyku saatin oturmuş", "Consistent sleep schedule"),
                       metin: L("Son \(yatislar.count) gecede yatış saatin \(Int(aralik * 60)) dakika içinde kaldı. Bu düzen dikkat ve ruh hali için en güçlü temellerden biri; böyle devam.", "Over the last \(yatislar.count) nights, your bedtime stayed within \(Int(aralik * 60)) minutes. That consistency is one of the strongest foundations for focus and mood—keep it up."),
                       neden: L("Düzenli uyku saati toplam süre kadar önemli: vücut saati uykuya hazırlanmayı önceden başlatır, uykuya dalma hızlanır.", "A regular schedule matters as much as total duration: your body clock starts preparing for sleep ahead of time, helping you drift off faster."),
                       veri: [(L("En erken", "Earliest"), saatYazi(enErken)), (L("En geç", "Latest"), saatYazi(enGec))])
            }
        }

        // Social jet lag: difference in sleep midpoint between weekends and weekdays (last 14 days)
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
                       baslik: L("Hafta sonu jet lag'i: \(Bicim.sure(Int(fark * 60)))", "Weekend jet lag: \(Bicim.sure(Int(fark * 60)))"),
                       metin: L("Hafta sonu uykunun ortası hafta içine göre bu kadar kayıyor; pazartesi sabahlarının zor geçmesinin sebebi bu. Hafta sonu kalkışı en fazla 1 saat ötele.", "Your weekend sleep midpoint shifts this much compared to weekdays—that's why Monday mornings feel tough. Limit weekend sleeping in to 1 hour."),
                       neden: L("Hafta içi ve hafta sonu arasındaki uyku saati farkına 'sosyal jet lag' denir; her hafta saat dilimi değiştirmek gibi etki yapar, yorgunluk ve dikkat sorunlarıyla ilişkilendirilir.", "The sleep timing gap between weekdays and weekends is called 'social jet lag'; it hits like changing time zones every week and is linked to fatigue and focus issues."),
                       veri: [(L("Hafta içi orta", "Weekday midpoint"), saatYazi(haftaIci.reduce(0, +) / Double(haftaIci.count))),
                              (L("Hafta sonu orta", "Weekend midpoint"), saatYazi(haftaSonu.reduce(0, +) / Double(haftaSonu.count)))])
            }
        }
    }

    // MARK: Movement

    private static func hareketKurallari(_ b: Baglam, _ t: inout Toplayici) {
        if !b.saatVerisiVar {
            t.ekle("telefon-adim", .bilgi, .genel, "iphone", 12,
                   baslik: L("Adımlar şimdilik telefondan geliyor", "Steps currently come from your phone"),
                   metin: L("Telefon masada ya da çantadayken adım saymaz; gerçek hareketin buradakinden fazla olabilir. Saat bağlanınca adım, uyku ve nabız birlikte ölçülecek.", "Your phone doesn't count steps on a desk or in a bag, so you may be moving more than shown. Once a watch is connected, steps, sleep, and heart rate will be measured together."),
                   neden: L("Telefonun adım sayarı yalnız üzerinde taşındığında çalışır. Bilek cihazı gün boyu sürekli ölçer, uyku ve nabzı da ekler; öneriler de buna göre zenginleşir.", "A phone's step counter only works while you carry it. A wrist device tracks continuously all day and adds sleep and heart rate, making your tips richer."),
                   veri: [(L("Kaynak", "Source"), L("telefon", "phone")), (L("Uyku/nabız", "Sleep/HR"), L("henüz yok", "not yet"))])
        }
        guard let g = b.bugun, let adim = g.adim else { return }
        let hedef = b.adimHedefi
        let eksik = max(hedef - adim, 0)
        let yuruyus = Int((Double(eksik) / 105).rounded(.up))
        let saatlik = g.adimSaatlik

        if adim >= hedef {
            var v: [(String, String)] = [(L("Adım", "Steps"), Bicim.sayi(adim)), (L("Hedef", "Goal"), Bicim.sayi(hedef))]
            if let m = g.mesafeKm { v.append((L("Mesafe", "Distance"), km(m))) }
            t.ekle("adim-tamam", .iyi, .hareket, "checkmark.seal.fill", 35,
                   baslik: L("Adım hedefi tamam: \(Bicim.sayi(adim))", "Step goal reached: \(Bicim.sayi(adim))"),
                   metin: L("Bugünkü hareket yeterli. Akşam 5–10 dakikalık esneme kasları gevşetir ve uykuya geçişi kolaylaştırır.", "You've moved enough today. A 5–10 min evening stretch relaxes muscles and makes falling asleep easier."),
                   neden: L("Günde yaklaşık 7.000–8.000 adım, gençlerde uzun vadeli sağlık faydalarının büyük kısmını sağlar; bunun üstü kondisyonu ve ruh halini ek olarak destekler.", "About 7,000–8,000 steps a day provides most long-term health benefits for young adults; anything beyond further supports fitness and mood."),
                   veri: v)
        } else if b.saat >= 9 {
            let gecen = min(max(Double(b.saat - 8) + Double(b.dakika) / 60, 0), 14)
            let beklenen = Int(Double(hedef) * gecen / 14)
            let geri = beklenen - adim
            let v: [(String, String)] = [(L("Şu an", "Now"), Bicim.sayi(adim)), (L("Bu saatte beklenen", "Expected by now"), Bicim.sayi(beklenen)), (L("Kalan", "Remaining"), Bicim.sayi(eksik))]
            if b.saat >= 20 {
                t.ekle("adim-son", .bilgi, .hareket, "flag.checkered", 54,
                       baslik: L("Hedefe \(Bicim.sayi(eksik)) adım kaldı", "\(Bicim.sayi(eksik)) steps left to your goal"),
                       metin: L("Günü bitirmeden yaklaşık \(yuruyus) dakikalık bir akşam yürüyüşüyle hedef tamam. Yemekten sonra yaparsan sindirime ve uykuna da iyi gelir.", "A roughly \(yuruyus) min evening walk wraps up your goal before bed. Doing it after dinner also helps digestion and sleep."),
                       neden: L("Akşam yapılan hafif yürüyüş uykuyu bozmaz, aksine gevşemeye yardım eder; yoğun egzersizi ise yatmadan en az bir saat önce bitirmek daha iyi.", "A light evening walk won't disrupt sleep—it actually helps you wind down. Intense workouts are best finished at least an hour before bed."),
                       veri: v)
            } else if geri > hedef / 5 {
                t.ekle("adim-geri", .dikkat, .hareket, "figure.walk", b.saat >= 18 ? 70 : 50,
                       baslik: L("Hareket \(Bicim.sayi(geri)) adım geride", "\(Bicim.sayi(geri)) steps behind pace"),
                       metin: L("Hedefe yaklaşık \(yuruyus) dakikalık tempolu yürüyüş kaldı. Ders aralarında 10'ar dakika yürümek ya da otobüsten bir durak önce inmek en kolay yol.", "You have about a \(yuruyus) min brisk walk left to your goal. Taking 10 min walks between classes or getting off the bus one stop early is the easiest way."),
                       neden: L("Yürüyüş beyne giden kan akışını artırır; çalışma arasındaki kısa yürüyüşlerden sonra odaklanmanın toparlandığı gösterilmiş. Dakikada ~100 adım orta tempo sayılır.", "Walking boosts blood flow to the brain; short walks during study breaks have been shown to restore focus. About ~100 steps per min counts as a moderate pace."),
                       veri: v)
            } else {
                t.ekle("adim-yolda", .bilgi, .hareket, "figure.walk.motion", 20,
                       baslik: L("Hareket yolunda: \(Bicim.sayi(adim))", "On track: \(Bicim.sayi(adim))"),
                       metin: L("Bu saat için iyi gidiyorsun. Hedefe yaklaşık \(yuruyus) dakikalık yürüyüş kaldı.", "You're doing well for this hour. About a \(yuruyus) min walk left to your goal."),
                       neden: L("Hedefi gün içine yaymak akşam tek seferde tamamlamaktan daha faydalı; düzenli hareket uzun oturmanın etkisini azaltır.", "Spreading your goal throughout the day is better than doing it all at night; regular movement offsets long periods of sitting."),
                       veri: v)
            }
        }

        if let s = saatlik, b.saat >= 10, b.saat <= 22 {
            let son2 = s[max(b.saat - 2, 0)..<b.saat].reduce(0, +)
            if son2 < 150 {
                t.ekle("hareketsiz", .dikkat, .hareket, "chair.fill", 65,
                       baslik: L("2 saattir neredeyse hareketsizsin", "Almost inactive for 2 hours"),
                       metin: L("Son iki saatte \(son2) adım. 5 dakika kalk: su doldur, bir kat merdiven in-çık, omuzlarını çevir.", "\(son2) steps in the last two hours. Get up for 5 min: refill your water, go up and down a flight of stairs, roll your shoulders."),
                       neden: L("Uzun kesintisiz oturmak, toplam egzersizden bağımsız olarak kan şekeri ve dolaşımı olumsuz etkiler; her 30–60 dakikada birkaç dakika kalkmak bu etkiyi büyük ölçüde azaltır.", "Long uninterrupted sitting hurts blood sugar and circulation regardless of total exercise; standing up for a few minutes every 30–60 min greatly reduces this effect."),
                       veri: [(L("Son 2 saat", "Last 2 h"), L("\(son2) adım", "\(son2) steps")), (L("Önerilen", "Recommended"), L("saatte 250+", "250+/h"))])
            }
            if b.saat >= 17 {
                let bitis = min(b.saat - 1, 22)
                if bitis >= 8 {
                    let bos = s[8...bitis].filter { $0 < 100 }.count
                    if bos >= 6 {
                        t.ekle("oturma-toplam", .dikkat, .hareket, "sofa.fill", 47,
                               baslik: L("Bugün \(bos) saat hareketsiz geçti", "\(bos) inactive hours today"),
                               metin: L("Yarın çalışma bloklarını 50 dakikaya böl ve her bloğun sonunda 5–10 dakika yürü; adım hedefi de kendiliğinden dolar.", "Tomorrow, split study blocks into 50 min and walk 5–10 min after each one; your step goal will take care of itself."),
                               neden: L("Gün içine yayılmış küçük hareketler, akşam yapılan tek seferlik spordan farklı olarak uzun oturuşun metabolik etkisini doğrudan kırar.", "Unlike a single evening workout, small bursts of movement spread through the day directly break up the metabolic effects of prolonged sitting."),
                               veri: [(L("Hareketsiz saat", "Inactive hours"), "\(bos)"), (L("Aktif saat", "Active hours"), "\(s[8...bitis].filter { $0 >= 100 }.count)")])
                    }
                }
            }
            let aktif = s.filter { $0 >= 100 }.count
            if aktif >= b.aktifSaatHedefi {
                t.ekle("aktif-saat", .iyi, .hareket, "figure.stand", 27,
                       baslik: L("Aktif saat hedefi tamam: \(aktif)/\(b.aktifSaatHedefi)", "Active hours goal reached: \(aktif)/\(b.aktifSaatHedefi)"),
                       metin: L("Gün boyunca saatte en az bir kez hareket ettin; uzun oturuşları bölmek tam olarak bu.", "You moved at least once an hour throughout the day—that's exactly how to break up long sitting."),
                       neden: L("Saat başı kısa hareket dolaşımı ve kan şekeri dengesini korur; saatindeki mavi halka da bu fikre dayanıyor.", "A brief move each hour supports circulation and steady blood sugar; that's the same idea behind the blue ring on your watch."),
                       veri: [(L("Aktif saat", "Active hours"), "\(aktif)"), (L("Hedef", "Goal"), "\(b.aktifSaatHedefi)")])
            }
            if (19...21).contains(b.saat), s[b.saat - 1] < 300 {
                t.ekle("aksam-yuruyus", .bilgi, .hareket, "fork.knife", 37,
                       baslik: L("Akşam yemeğinden sonra 10 dakika yürü", "Walk for 10 min after dinner"),
                       metin: L("Son bir saatte \(s[b.saat - 1]) adım. Yemekten sonraki kısa bir tur hem sindirime hem uykuya iyi gelir.", "\(s[b.saat - 1]) steps in the last hour. A short stroll after dinner helps both digestion and sleep."),
                       neden: L("Yemekten sonraki kısa yürüyüş (2–15 dakika bile) kan şekeri yükselmesini belirgin azaltır ve ağır yemek sonrası çöküş hissini hafifletir.", "A short walk after eating (even 2–15 min) noticeably lowers blood sugar spikes and eases that heavy post-meal slump."),
                       veri: [(L("Son 1 saat", "Last 1 h"), L("\(s[b.saat - 1]) adım", "\(s[b.saat - 1]) steps"))])
            }
        }

        // Streak, record, yesterday's low day
        var seri = 0
        let bugunTamam = adim >= hedef
        for gun in (bugunTamam ? b.gunler : b.gecmis).reversed() {
            guard (gun.adim ?? 0) >= hedef else { break }
            seri += 1
        }
        if seri >= 3 {
            t.ekle("adim-seri", .iyi, .hareket, "flame.fill", 33,
                   baslik: L("\(seri) gündür adım hedefi tamam", "Step goal hit \(seri) days in a row"),
                   metin: bugunTamam ? L("Seri devam ediyor; yarın da aynı tempo.", "The streak continues—keep the same pace tomorrow.") : L("Seriyi bozmamak için bugün \(Bicim.sayi(eksik)) adım kaldı (~\(yuruyus) dk yürüyüş).", "To keep your streak alive, you have \(Bicim.sayi(eksik)) steps left today (~\(yuruyus) min walk)."),
                   neden: L("Alışkanlıklar tekrarla otomatikleşir; düzenli hareket serisi motivasyonu da kendi kendine besler.", "Habits become automatic through repetition; a steady movement streak also fuels its own motivation."),
                   veri: [(L("Seri", "Streak"), L("\(seri) gün", "\(seri) days")), (L("Hedef", "Goal"), Bicim.sayi(hedef))])
        }
        let onceki = b.gecmis.compactMap(\.adim)
        if onceki.count >= 7, let enIyi = onceki.max(), adim > enIyi, adim >= 5000 {
            t.ekle("adim-rekor", .iyi, .hareket, "trophy.fill", 41,
                   baslik: L("30 günün rekoru: \(Bicim.sayi(adim)) adım", "30-day record: \(Bicim.sayi(adim)) steps"),
                   metin: L("Son 30 günün en hareketli günü. Bu gece iyi uyku kasları ve enerjiyi toparlar; yarın hafif tempo yeterli.", "Your most active day in the last 30 days. Good sleep tonight helps recovery and energy; an easy pace is plenty tomorrow."),
                   neden: L("Normalden belirgin hareketli günlerin ardından toparlanma için uyku ve su ihtiyacı artar.", "After noticeably more active days than usual, your body needs extra sleep and water for recovery."),
                   veri: [(L("Bugün", "Today"), Bicim.sayi(adim)), (L("Önceki rekor", "Previous record"), Bicim.sayi(enIyi))])
        }
        if let d = b.dun?.adim, d < 3000, b.saat < 15, !bugunTamam {
            t.ekle("dun-dusuk", .bilgi, .hareket, "arrow.uturn.up", 39,
                   baslik: L("Dün çok az hareket: \(Bicim.sayi(d)) adım", "Very low movement yesterday: \(Bicim.sayi(d)) steps"),
                   metin: L("Bugün telafi için ekstra 20 dakikalık yürüyüş planla; öğle arasında kısa bir tur ya da otobüsten bir durak önce inmek yeter.", "Plan an extra 20 min walk today to make up for it; a short loop at lunch or getting off the bus one stop early is enough."),
                   neden: L("Az hareketli günler art arda gelince kondisyon ve uyku kalitesi hızla düşer; tek günlük düşüş ertesi gün telafi edilirse etkisi kalmaz.", "Back-to-back inactive days quickly drag down fitness and sleep quality; making up a single low day the next day erases the dip."),
                   veri: [(L("Dün", "Yesterday"), Bicim.sayi(d)), (L("Hedef", "Goal"), Bicim.sayi(hedef))])
        }

        // Weekly trend
        let buHafta = b.son7.compactMap(\.adim)
        let gecenHafta = Array(b.gunler.dropLast(7).suffix(7)).compactMap(\.adim)
        if buHafta.count >= 4, gecenHafta.count >= 4, let a = ort(buHafta), let o = ort(gecenHafta), o > 0 {
            let degisim = (a - o) / o * 100
            if abs(degisim) >= 15 {
                let artti = degisim > 0
                t.ekle("trend", artti ? .iyi : .bilgi, .hareket, artti ? "arrow.up.right" : "arrow.down.right", 25,
                       baslik: artti ? L("Bu hafta %\(Int(degisim)) daha hareketlisin", "You're \(Int(degisim))% more active this week") : L("Bu hafta hareket %\(Int(-degisim)) düştü", "Movement dropped \(Int(-degisim))% this week"),
                       metin: artti ? L("Günlük ortalaman \(Bicim.sayi(Int(a))) adıma çıktı. Böyle devam.", "Your daily average climbed to \(Bicim.sayi(Int(a))) steps. Keep it up.") : L("Günlük ortalaman \(Bicim.sayi(Int(a))) adım. Sınav dönemi masa başını artırır; her gün en az bir yürüyüş planla.", "Your daily average is \(Bicim.sayi(Int(a))) steps. Exam periods add desk time; plan at least one walk each day."),
                       neden: artti ? L("Kademeli artış kondisyonu sakatlık riski olmadan geliştirir; haftalık %10–20 artış sürdürülebilir bir tempo.", "Gradual increases build fitness without injury risk; a 10–20% weekly bump is a sustainable pace.") : L("Yoğun dönemlerde hareket fark edilmeden düşer; haftalık ortalamaya bakmak bunu tek tek günlerden daha erken yakalar.", "During busy periods, activity quietly drops; watching your weekly average catches it sooner than looking at single days."),
                       veri: [(L("Bu hafta ort.", "This week avg."), Bicim.sayi(Int(a))), (L("Geçen hafta", "Last week"), Bicim.sayi(Int(o)))])
            }
        }
    }

    // MARK: Heart and recovery

    private static func kalpKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let dinlenmeGecmis = b.gecmis.compactMap(\.dinlenme)
        let dinlenmeNeden = L("Dinlenme nabzı, vücudun ne kadar toparlandığının en basit göstergesi. Kişisel ortalamanın 5+ üstüne çıkması genelde az uyku, stres, yoğun antrenman, susuzluk ya da başlayan bir hastalığa işaret eder; düşmesi iyi toparlanmayı gösterir.", "Resting heart rate is the simplest sign of your body's recovery. A reading 5+ above your personal average usually points to short sleep, stress, hard training, dehydration, or coming down with something; a lower value signals good recovery.")
        if let d = b.bugun?.dinlenme, dinlenmeGecmis.count >= 5, let taban = ort(dinlenmeGecmis) {
            let v: [(String, String)] = [(L("Bugün", "Today"), "\(d) bpm"), (L("30 gün ort.", "30-day avg."), "\(Int(taban)) bpm"), (L("Fark", "Diff."), String(format: "%+d", d - Int(taban)))]
            if Double(d) >= taban + 5 {
                t.ekle("dinlenme-yuksek", .dikkat, .kalp, "heart.text.square.fill", 80,
                       baslik: L("Dinlenme nabzın yüksek: \(d) bpm", "Elevated resting heart rate: \(d) bpm"),
                       metin: L("Normalin \(Int(taban)). Bugün ağır antrenman yapma, bol su iç, erken yat. Birkaç gün sürerse ve halsizlik ya da ateş varsa doktora görün.", "Your normal is \(Int(taban)). Skip hard workouts today, drink plenty of water, and go to bed early. See a doctor if it lasts a few days with fatigue or fever."),
                       neden: dinlenmeNeden, veri: v)
            } else if Double(d) <= taban - 3 {
                t.ekle("dinlenme-iyi", .iyi, .kalp, "heart.fill", 30,
                       baslik: L("Kalbin dinlenmiş: \(d) bpm", "Your heart is well rested: \(d) bpm"),
                       metin: L("Dinlenme nabzın normalinden düşük, vücudun iyi toparlanmış. Zor bir antrenman ya da yoğun çalışma için iyi gün.", "Your resting heart rate is below normal, showing strong recovery. It's a good day for a hard workout or focused study."),
                       neden: dinlenmeNeden, veri: v)
            }
        }

        // 7-day resting heart rate trend
        let son7 = b.son7.compactMap(\.dinlenme)
        let onceki21 = Array(b.gunler.dropLast(7).suffix(21)).compactMap(\.dinlenme)
        if son7.count >= 5, onceki21.count >= 10, let a = ort(son7), let o = ort(onceki21) {
            let fark = a - o
            if fark >= 3 {
                t.ekle("dinlenme-trend", .dikkat, .kalp, "chart.line.uptrend.xyaxis", 63,
                       baslik: L("Dinlenme nabzın bir haftadır yükseliyor", "Your resting heart rate has risen for a week"),
                       metin: L("Son 7 gün ortalaman \(Int(a)), önceki üç hafta \(Int(o)). Bu hafta uyku düzenine ve antrenman yüküne bak, 1–2 tam dinlenme günü ekle.", "Your 7-day average is \(Int(a)), compared to \(Int(o)) over the prior three weeks. Review your sleep and training load this week and add 1–2 full rest days."),
                       neden: L("Dinlenme nabzındaki kalıcı artış, yetersiz toparlanmanın ve süregelen stresin en güvenilir göstergelerinden biri; tek günlük yükselişten çok daha anlamlıdır.", "A sustained rise in resting heart rate is one of the most reliable signs of poor recovery and ongoing stress—much more meaningful than a one-day spike."),
                       veri: [(L("Son 7 gün", "Last 7 days"), "\(Int(a)) bpm"), (L("Önceki 3 hafta", "Prior 3 weeks"), "\(Int(o)) bpm")])
            } else if fark <= -3 {
                t.ekle("kondisyon", .iyi, .kalp, "chart.line.downtrend.xyaxis", 34,
                       baslik: L("Kondisyonun gelişiyor", "Your fitness is improving"),
                       metin: L("Dinlenme nabzın son haftada önceki üç haftaya göre \(Int(-fark)) bpm düştü. Yaptığın hareket karşılığını veriyor.", "Your resting heart rate dropped \(Int(-fark)) bpm over the last week compared to the prior three weeks. Your movement is paying off."),
                       neden: L("Kalp kondisyon kazandıkça her atışta daha çok kan pompalar; bu yüzden dinlenme nabzı haftalar içinde düşer.", "As your heart gets fitter, it pumps more blood with each beat, so your resting heart rate drops over the weeks."),
                       veri: [(L("Son 7 gün", "Last 7 days"), "\(Int(a)) bpm"), (L("Önceki 3 hafta", "Prior 3 weeks"), "\(Int(o)) bpm")])
            }
        }

        // HRV
        let hrvGecmis = b.gecmis.compactMap { $0.hrvGece.map { Int($0.rounded()) } }
        let hrvNeden = L("HRV, kalp atımları arasındaki sürenin değişkenliği. Yüksekken vücut dinlenme modundadır; kişisel ortalamanın belirgin altına inmesi yorgunluk, stres, az uyku ya da hastalık habercisi olabilir.", "HRV is the variation in time between heartbeats. Higher values mean your body is in rest mode; a noticeable drop below your personal average can signal fatigue, stress, short sleep, or illness.")
        if let h = b.bugun?.hrvGece.map({ Int($0.rounded()) }), hrvGecmis.count >= 5, let taban = ort(hrvGecmis) {
            let v: [(String, String)] = [(L("Bugün", "Today"), "\(h) ms"), (L("Ortalama", "Average"), "\(Int(taban)) ms")]
            if Double(h) < taban * 0.8 {
                t.ekle("hrv-dusuk", .dikkat, .kalp, "waveform.path.ecg", 60,
                       baslik: L("Toparlanma düşük: HRV \(h) ms", "Low recovery: HRV \(h) ms"),
                       metin: L("Ortalamanın belirgin altındasın; vücut yorgun ya da stresli. Bugün hafif tempo: yürüyüş evet, ağır spor hayır. Akşam 10 dakika sakin nefes egzersizi iyi gelir.", "You're well below your average; your body is tired or stressed. Take it easy today: walking is fine, heavy workouts aren't. 10 min of calm breathing tonight will help."),
                       neden: hrvNeden, veri: v)
            } else if Double(h) >= taban * 1.15 {
                t.ekle("hrv-iyi", .iyi, .kalp, "waveform.path.ecg", 29,
                       baslik: L("Toparlanman çok iyi: HRV \(h) ms", "Great recovery: HRV \(h) ms"),
                       metin: L("Ortalamanın üstündesin. Zor bir antrenman ya da uzun bir çalışma günü için vücut hazır.", "You're above your average. Your body is ready for a tough workout or a long study day."),
                       neden: hrvNeden, veri: v)
            }
        }

        // Blood oxygen
        if let s = b.bugun?.spo2, s < 94 {
            t.ekle("spo2", s < 92 ? .uyari : .bilgi, .kalp, "lungs.fill", s < 92 ? 95 : 50,
                   baslik: L("Kan oksijeni düşük ölçülmüş: %\(s)", "Blood oxygen measured low: \(s)%"),
                   metin: L("Saati bileğinin bir parmak üstüne sıkıca takıp otururken tekrar ölç. Tekrar %92'nin altında çıkıyorsa ve nefes darlığın varsa bir sağlık kuruluşuna başvur.", "Fasten your watch snugly one finger above your wrist bone and re-measure while seated. If it stays below 92% and you feel short of breath, seek medical care."),
                   neden: L("Normal kan oksijeni %95–100. Bilekten optik ölçüm hareket, soğuk el ve gevşek kayışla kolayca yanlış düşük çıkar; tek ölçüme değil tekrarlayan ölçümlere bak.", "Normal blood oxygen is 95–100%. Optical wrist readings easily read falsely low from movement, cold hands, or a loose band; go by repeated readings, not a single one."),
                   veri: [(L("Ortalama", "Average"), L("%\(s)", "\(s)%")), (L("Normal", "Normal"), L("%95–100", "95–100%"))])
        }

        let taban = dinlenmeTabani(b)

        // Heart rate during sleep
        if let g = b.bugun, let bas = Tarih.coz(g.uykuBas), let bit = Tarih.coz(g.uykuBit) {
            let noktalar = ((b.dun?.nabizSeri ?? []) + (g.nabizSeri ?? [])).compactMap { n -> Int? in
                guard let z = Tarih.coz(n.t), z >= bas, z <= bit else { return nil }
                return n.v
            }
            if noktalar.count >= 8, let o = ort(noktalar), o >= Double(taban + 10) {
                t.ekle("gece-nabiz", .bilgi, .kalp, "bed.double.circle.fill", 49,
                       baslik: L("Uykuda nabzın yüksek seyretmiş: ort \(Int(o))", "Heart rate ran high during sleep: avg. \(Int(o))"),
                       metin: L("Akşam yemeğini yatmadan 3 saat önce bitir, akşam kafein alma, ağır antrenmanı akşamın erken saatine çek.", "Finish dinner 3 hours before bed, skip evening caffeine, and move heavy workouts earlier in the evening."),
                       neden: L("Uykuda nabız normalde günün en düşük seviyesine iner; yüksek kalması vücudun gece tam dinlenemediğini gösterir. Geç ve ağır yemek, kafein, geç antrenman, stres ya da başlayan bir hastalık sık sebeplerdir.", "Heart rate normally drops to its daily low during sleep; staying high suggests your body didn't fully rest overnight. Late heavy meals, caffeine, late workouts, stress, or early illness are common causes."),
                       veri: [(L("Uykuda ort.", "Sleep avg."), "\(Int(o)) bpm"), (L("Dinlenme", "Resting"), "\(taban) bpm")])
            }
        }

        // Heart rate spikes while inactive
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
                       baslik: L("Hareketsizken nabzın \(saatler.count) kez yükseldi", "Your heart rate spiked \(saatler.count) times while inactive"),
                       metin: L("\(liste) civarında yerinden kalkmadan nabzın 30+ arttı. Bu anlar genelde kahve, stres ya da yoğun odaklanma anlarıdır; o saatlerde ne yaptığını hatırlamaya çalış.", "Around \(liste), your heart rate rose 30+ without moving. These moments are usually caffeine, stress, or intense focus—try recalling what you were doing then."),
                       neden: L("Hareket olmadan yükselen nabız, sempatik sinir sisteminin ('savaş ya da kaç') devreye girdiğini gösterir. Sık tekrarlıyorsa kısa nefes molaları (4 saniye al, 6 saniye ver) sistemi sakinleştirir.", "A rising heart rate without movement signals the sympathetic nervous system ('fight or flight') kicking in. If it happens often, short breathing breaks (inhale 4 s, exhale 6 s) help calm it down."),
                       veri: [(L("Dinlenme", "Resting"), "\(taban) bpm"), (L("Eşik", "Threshold"), "\(taban + 30) bpm"), (L("Kaç saat", "Hours"), "\(saatler.count)")])
            }
        }

        // High peak on a non-workout day
        if let g = b.bugun, let mx = g.nabizMax, (g.antrenman ?? []).isEmpty, Double(mx) >= Double(b.maks) * 0.85 {
            t.ekle("zirve", .bilgi, .kalp, "chart.line.uptrend.xyaxis", 48,
                   baslik: L("Bugünkü en yüksek nabzın: \(mx) bpm", "Your highest heart rate today: \(mx) bpm"),
                   metin: L("Antrenman kaydı yokken maksimum nabzına çok yaklaşmışsın. Koşturma ya da merdivense normal; otururken olduysa ve çarpıntı hissettiysen not al, tekrar ederse doktora danış.", "You got close to your max heart rate without a logged workout. That's normal if rushing or climbing stairs; if it happened while sitting with palpitations, note it and check with a doctor if it repeats."),
                   neden: L("Günlük hayatta nabzın kısa süre yükselmesi normaldir; önemli olan hareketsizken ve belirtilerle birlikte yükselmesidir. Bilek sensörü hareket sırasında ara sıra yanlış yüksek okuyabilir.", "Brief heart rate spikes are normal in daily life; what matters is spikes while resting or with symptoms. Wrist sensors can also read falsely high during movement."),
                   veri: [(L("En yüksek", "Highest"), "\(mx) bpm"), (L("Tahmini maksimum", "Estimated max"), "\(b.maks) bpm")])
        }

        // Weight change
        let kilolar = b.gunler.suffix(14).compactMap { g in g.kilo.map { (g.tarih, $0) } }
        if kilolar.count >= 2, let ilk = kilolar.first, let son = kilolar.last {
            let fark = son.1 - ilk.1
            let gun = max(Calendar.current.dateComponents([.day], from: ilk.0, to: son.0).day ?? 0, 1)
            if abs(fark) >= 1.0 && gun <= 10 {
                t.ekle("kilo", .bilgi, .genel, "scalemass.fill", 31,
                       baslik: String(format: L("Kilon %d günde %+.1f kg değişti", "In %d days, your weight changed by %+.1f kg"), gun, fark).ondalik,
                       metin: L("Kısa sürede görülen bu değişimin çoğu su ve sindirim içeriğidir. Her gün aynı saatte (sabah, tuvaletten sonra) tartılırsan eğilim daha net görünür.", "Most short-term shifts like this are water and digestion. Weighing yourself at the same time daily (morning, after the bathroom) makes the trend clearer."),
                       neden: L("Vücut ağırlığı gün içinde 1–2 kg oynayabilir; gerçek yağ ya da kas değişimi haftalar içinde görünür.", "Body weight can fluctuate 1–2 kg within a day; real fat or muscle changes show up over weeks."),
                       veri: [(L("İlk", "First"), String(format: "%.1f kg", ilk.1)), (L("Son", "Last"), String(format: "%.1f kg", son.1))])
            }
        }
    }

    // MARK: Workouts

    private static func antrenmanKurallari(_ b: Baglam, _ t: inout Toplayici) {
        let bugunku = b.bugun?.antrenman ?? []
        if !bugunku.isEmpty {
            let dk = bugunku.reduce(0) { $0 + $1.dk }
            let enYuksek = bugunku.compactMap(\.nabiz).max()
            let oran = enYuksek.map { Double($0) / Double(b.maks) } ?? 0
            var v: [(String, String)] = [(L("Tür", "Type"), bugunku.map { Antrenman.ad($0.tur) }.joined(separator: ", ")), (L("Süre", "Duration"), L("\(dk) dk", "\(dk) min"))]
            let mesafe = bugunku.compactMap(\.km).reduce(0, +)
            if mesafe > 0 { v.append((L("Mesafe", "Distance"), km(mesafe))) }
            if let n = enYuksek { v.append((L("Ort. nabız", "Avg. heart rate"), "\(n) bpm")) }
            if oran >= 0.8 {
                t.ekle("antrenman", .iyi, .antrenman, "flame.fill", 46,
                       baslik: L("Yoğun antrenman: \(dk) dk", "Intense workout: \(dk) min"),
                       metin: L("Ortalama nabzın maksimumunun %\(Int(oran * 100)) seviyesinde, yüksek yoğunluk. Sonraki 2 saatte protein ve su al; yarın hafif gün yap, aynı kas grubunu 48 saat dinlendir.", "Your average heart rate is at \(Int(oran * 100))% of your max—high intensity. Get protein and water over the next 2 hours, take it easy tomorrow, and rest the same muscle group for 48 hours."),
                       neden: L("Kaslar antrenman sırasında değil, sonrasındaki toparlanmada güçlenir. Yoğun seanslardan sonra 24–48 saat hafif tempo ve iyi uyku bu süreci tamamlar.", "Muscles get stronger during recovery after a workout, not during it. 24–48 hours of light activity and good sleep after intense sessions complete the process."),
                       veri: v)
            } else {
                t.ekle("antrenman", .iyi, .antrenman, "figure.run", 34,
                       baslik: L("Bugün \(dk) dk antrenman", "\(dk) min workout today"),
                       metin: L("Toparlanması kolay, orta tempolu bir seans. Su içmen ve bu gece iyi uyuman yeterli.", "A moderate session that's easy to recover from. Drinking water and sleeping well tonight is enough."),
                       neden: L("Orta yoğunlukta egzersiz kalp-damar sağlığını, uyku kalitesini ve ruh halini iyileştirir; haftalık hareket hedefine de doğrudan sayılır.", "Moderate exercise improves cardiovascular health, sleep quality, and mood, and counts directly toward your weekly activity goal."),
                       veri: v)
            }
        }

        let son3 = Array(b.gunler.suffix(3))
        let yogunGun = { (g: Gun) -> Bool in
            (g.antrenman ?? []).contains { Double($0.nabiz ?? 0) >= Double(b.maks) * 0.75 }
        }
        if son3.count == 3, son3.allSatisfy(yogunGun) {
            t.ekle("ard-arda", .dikkat, .antrenman, "battery.25percent", 64,
                   baslik: L("3 gündür yoğun antrenman", "3 days of intense workouts"),
                   metin: L("Bugün ya da yarın dinlenme günü yap: hafif yürüyüş ve esneme yeterli.", "Take a rest day today or tomorrow: a light walk and stretching are enough."),
                   neden: L("Kas ve sinir sistemi dinlenirken güçlenir; dinlenme günü olmadan yük birikir, performans düşer ve sakatlık riski artar.", "Your muscles and nervous system get stronger while you rest; without rest days, strain builds up, performance drops, and injury risk rises."),
                   veri: [(L("Yoğun gün", "Intense days"), "3"), (L("Eşik", "Threshold"), L("maks. nabzın %75'i", "75% of max HR"))])
        }

        guard b.saatVerisiVar else { return }
        let haftalik = b.son7.reduce(0) { top, g in top + (g.antrenman ?? []).reduce(0) { $0 + $1.dk } }
        let whoNeden = L("Dünya Sağlık Örgütü yetişkinlere haftada 150–300 dakika orta ya da 75–150 dakika yüksek yoğunlukta hareket öneriyor; bu düzey kalp hastalığı, depresyon ve uyku sorunları riskini belirgin azaltıyor.", "The World Health Organization recommends 150–300 minutes of moderate or 75–150 minutes of vigorous activity per week for adults; this noticeably lowers the risk of heart disease, depression, and sleep problems.")
        let ters = Array(b.gunler.reversed())
        let sonAntrenman = ters.firstIndex { !($0.antrenman ?? []).isEmpty }
        let ilkSaatGunu = b.gunler.firstIndex { $0.uykuDk != nil || $0.nabizSeri != nil } ?? b.gunler.count
        let saatliGun = b.gunler.count - ilkSaatGunu

        if haftalik >= 150 {
            t.ekle("haftalik-tamam", .iyi, .antrenman, "medal.fill", 32,
                   baslik: L("Haftalık egzersiz hedefi tamam: \(haftalik) dk", "Weekly exercise goal met: \(haftalik) min"),
                   metin: L("Son 7 günde önerilen 150 dakika geçildi. Bundan sonrası bonus; toparlanmayı ihmal etme.", "You passed the recommended 150 minutes in the last 7 days. Anything beyond this is a bonus—don't neglect recovery."),
                   neden: whoNeden,
                   veri: [(L("7 gün", "7 days"), L("\(haftalik) dk", "\(haftalik) min")), (L("Öneri", "Recommended"), L("150–300 dk", "150–300 min"))])
        } else if let i = sonAntrenman, i >= 4 {
            t.ekle("antrenman-yok", .bilgi, .antrenman, "figure.run", 35,
                   baslik: L("\(i) gündür antrenman yok", "No workout for \(i) days"),
                   metin: L("Bugün 25–30 dakikalık tempolu yürüyüş ya da hafif koşu yap; çalışma molasına iyi denk gelir.", "Take a 25–30 minute brisk walk or light jog today; it fits well into a work break."),
                   neden: whoNeden,
                   veri: [(L("Son antrenman", "Last workout"), L("\(i) gün önce", "\(i) days ago")), (L("7 günde", "Last 7 days"), L("\(haftalik) dk", "\(haftalik) min"))])
        } else if sonAntrenman == nil, saatliGun >= 4 {
            t.ekle("antrenman-yok", .bilgi, .antrenman, "figure.run", 35,
                   baslik: L("Saat bağlandığından beri antrenman yok", "No workouts since connecting your watch"),
                   metin: L("Haftalık hedefe ilk adım olarak bugün 25–30 dakikalık tempolu yürüyüş yap; saatte 'Yürüyüş' antrenmanı başlatırsan burada sayılır.", "Take a 25–30 minute brisk walk today as a first step toward your weekly goal; start a 'Walk' workout on your watch so it counts here."),
                   neden: whoNeden,
                   veri: [(L("Saatli gün", "Watch days"), "\(saatliGun)"), (L("7 günde", "Last 7 days"), L("\(haftalik) dk", "\(haftalik) min"))])
        } else if b.saat >= 12 && bugunku.isEmpty {
            let kalan = 150 - haftalik
            t.ekle("haftalik-eksik", .bilgi, .antrenman, "target", 30,
                   baslik: L("Haftalık egzersiz: \(haftalik)/150 dk", "Weekly exercise: \(haftalik)/150 min"),
                   metin: L("Hedefe \(kalan) dakika kaldı; \(Int((Double(kalan) / 30).rounded(.up))) tane 30 dakikalık tempolu yürüyüş ya da koşu yeter.", "\(kalan) minutes left to reach your goal—\(Int((Double(kalan) / 30).rounded(.up))) brisk 30-minute walks or jogs will do it."),
                   neden: whoNeden,
                   veri: [(L("7 gün", "7 days"), L("\(haftalik) dk", "\(haftalik) min")), (L("Kalan", "Remaining"), L("\(kalan) dk", "\(kalan) min"))])
        }
    }

    // MARK: If no rule matches

    private static func ozetKurali(_ b: Baglam, _ t: inout Toplayici) {
        let g = b.bugun
        var v: [(String, String)] = []
        if let a = g?.adim { v.append((L("Adım", "Steps"), Bicim.sayi(a))) }
        if let m = g?.mesafeKm { v.append((L("Mesafe", "Distance"), km(m))) }
        if let k = g?.aktifKcal { v.append((L("Aktif kalori", "Active calories"), "\(k) kcal")) }
        t.ekle("gun-ozeti", .bilgi, .genel, "list.bullet.rectangle.fill", 10,
               baslik: L("Bugün şu ana kadar", "So far today"),
               metin: L("Hareket, uyku ve kalp verilerinde dikkat çeken bir şey yok; gün dengeli gidiyor.", "Nothing stands out in your activity, sleep, or heart data; your day looks balanced."),
               neden: L("Öneriler senin kendi 30 günlük ortalamana göre hesaplanıyor; bir değer normalinden ayrıldığında burada nedeniyle birlikte görünür.", "Tips are based on your own 30-day personal average; when a value deviates from your norm, it appears here with the reason."),
               veri: v)
    }

    // MARK: Live heart rate

    static func canli(_ c: CanliNabiz, depo: SaglikDeposu, simdi: Date = Date()) -> Oneri? {
        guard let bpm = c.bpm else { return nil }
        let maks = maksNabiz
        let dinlenme = depo.bugun?.dinlenme ?? depo.son30.compactMap(\.dinlenme).last ?? 60
        let oran = Double(bpm) / Double(maks)
        let yuzde = Int((oran * 100).rounded())
        let saat = Calendar.current.component(.hour, from: simdi)
        let sure = c.esikUstuSure
        let sureYazi = sure >= 60 ? L("\(Int(sure / 60)) dk", "\(Int(sure / 60)) min") : L("\(Int(sure)) sn", "\(Int(sure)) s")
        let temel: [(String, String)] = [(L("Şu an", "Now"), "\(bpm) bpm"), (L("Dinlenme", "Resting"), "\(dinlenme) bpm"), (L("Maksimumun", "Of max"), L("%\(yuzde)", "\(yuzde)%"))]

        if bpm < 40 {
            return yap("dusuk", .uyari, "heart.slash.fill", 100,
                       baslik: L("Nabız çok düşük: \(bpm) bpm", "Very low heart rate: \(bpm) bpm"),
                       metin: L("Önce saatin bileğe tam oturduğunu kontrol et; gevşek saat yanlış okur. Gerçekten düşükse ve baş dönmesi, bayılacak gibi olma ya da nefes darlığı varsa otur ve yardım iste; belirtiler sürerse 112'yi ara.", "First check that your watch fits snugly on your wrist; a loose watch gives inaccurate readings. If it's truly low and you feel dizzy, faint, or short of breath, sit down and ask for help; call 112 if symptoms continue."),
                       neden: L("Uyanıkken 40'ın altı, düzenli antrenman yapan sporcular dışında nadirdir; çoğu zaman sensörün yanlış okumasıdır.", "A heart rate under 40 while awake is rare outside of trained athletes; it's usually a sensor misread."),
                       veri: temel)
        }
        if oran >= 0.92 {
            return yap("maks", .uyari, "exclamationmark.heart.fill", 100,
                       baslik: L("Maksimuma çok yakın: \(bpm) bpm", "Very close to max: \(bpm) bpm"),
                       metin: L("Tempoyu hemen düşür, yürüyerek soğu, su iç. Göğüs ağrısı, baskı hissi, baş dönmesi ya da düzensiz çarpıntı hissedersen dur ve 112'yi ara.", "Slow down right away, walk to cool down, and drink water. If you feel chest pain, pressure, dizziness, or irregular palpitations, stop and call 112."),
                       neden: L("Maksimum nabız yaşa göre 208 − 0,7 × yaş formülüyle tahmin edilir; senin için yaklaşık \(maks). Bu sınıra yakın uzun kalmak kalbi ve vücudu aşırı zorlar.", "Max heart rate is estimated by age as 208 − 0.7 × age—about \(maks) for you. Staying close to this limit for long puts too much strain on your heart and body."),
                       veri: temel + [(L("Tahmini maks.", "Est. max"), "\(maks) bpm")])
        }
        if let tp = toparlanma(c, maks: maks, simdi: simdi) { return tp }
        guard bpm >= c.esik else { return nil }

        if macBasinda {
            if saat < 5 {
                return yap("gece-canli", .dikkat, "moon.zzz.fill", 86,
                           baslik: L("Gece \(Tarih.saat.string(from: simdi)), nabzın \(bpm)", "It's \(Tarih.saat.string(from: simdi)) at night, heart rate \(bpm)"),
                           metin: L("Yüksek nabızla uykuya dalmak zor. Ekranı kapat, ışığı kıs, 5 dakika 4-7-8 nefesi yap (4 saniye al, 7 tut, 8 saniyede ver), sonra yatağa geç.", "It's hard to fall asleep with a high heart rate. Turn off the screen, dim the lights, do 4-7-8 breathing for 5 minutes (inhale 4 s, hold 7 s, exhale 8 s), then head to bed."),
                           neden: L("Uykuya geçiş için nabzın ve vücut ısısının düşmesi gerekir; gece geç saatteki uyarılma (ekran, kafein, kaygı) bunu geciktirir.", "Your heart rate and body temperature need to drop to fall asleep; late-night stimulation (screens, caffeine, anxiety) delays this."),
                           veri: temel)
            }
            if bpm >= 130 && sure >= 300 {
                return yap("otur-cok", .uyari, "exclamationmark.heart.fill", 98,
                           baslik: L("Otururken \(bpm) bpm, \(sureYazi) sürüyor", "\(bpm) bpm while sitting, for \(sureYazi)"),
                           metin: L("Mac başında hareketsizken bu kadar yüksek nabız beklenmez. Çalışmayı bırak, 5 dakika uzan, yavaş nefes al (4 saniye al, 6 saniye ver), su iç. 15 dakikada inmezse ya da çarpıntı, göğüs ağrısı, nefes darlığı, baş dönmesi eşlik ediyorsa bir sağlık kuruluşuna başvur.", "A heart rate this high isn't expected while sitting still at your Mac. Stop working, lie down for 5 minutes, breathe slowly (inhale 4 s, exhale 6 s), and drink water. If it doesn't come down within 15 minutes—or comes with palpitations, chest pain, shortness of breath, or dizziness—seek medical care."),
                           neden: L("Hareketsizken uzun süre yüksek kalan nabız beklenen bir durum değil; kafein ya da kaygı gibi zararsız sebepleri de olabilir, ama belirtilerle birlikteyse değerlendirilmesi gerekir.", "A heart rate that stays high while sitting still isn't normal. It can have harmless causes like caffeine or anxiety, but if it comes with symptoms, it should be checked."),
                           veri: temel + [(L("Süre", "Duration"), sureYazi)])
            }
            if let artis = c.son2DakikaArtis, artis >= 20 {
                return yap("ani-yukselis", .dikkat, "bolt.heart.fill", 84,
                           baslik: L("Nabzın 2 dakikada \(artis) arttı", "Heart rate jumped \(artis) in 2 min"),
                           metin: L("Yerinden kalkmadan böyle bir sıçrama genelde ani bir stres anıdır: zor bir soru, kötü bir haber, bir bildirim. 1 dakika dur: 4 saniye nefes al, 6 saniyede ver.", "A jump like this without getting up is usually a sudden moment of stress: a tough question, bad news, or a notification. Pause for 1 minute: inhale for 4 s, exhale for 6 s."),
                           neden: L("Ani stres, sempatik sinir sistemini ('savaş ya da kaç') saniyeler içinde devreye sokar. Nefesi yavaşlatmak bu tepkiyi söndürmenin en hızlı yolu.", "Sudden stress activates your sympathetic nervous system ('fight or flight') within seconds. Slowing your breathing is the fastest way to calm that response."),
                           veri: temel + [(L("Artış", "Spike"), "+\(artis)")])
            }
            if bpm >= dinlenme + 40 {
                return yap("otur-yuksek", .dikkat, "heart.circle.fill", 85,
                           baslik: L("Otururken nabzın \(bpm)", "Heart rate \(bpm) while sitting"),
                           metin: L("Dinlenme nabzının \(bpm - dinlenme) üstündesin ve Mac başındasın. Sık sebepler: kahve, enerji içeceği, stres ya da sınav kaygısı, az uyku, susuzluk. Bir dakika dur: 4 saniye nefes al, 4 tut, 6 saniyede ver; 5 tur yap ve bir bardak su iç.", "You're \(bpm - dinlenme) bpm above your resting heart rate while at your Mac. Common causes: coffee, energy drinks, stress or test anxiety, little sleep, dehydration. Pause for a minute: inhale 4 s, hold 4 s, exhale 6 s for 5 rounds, and drink a glass of water."),
                           neden: L("Hareket yokken nabzın dinlenme değerinin çok üstüne çıkması stres hormonlarının (adrenalin) ya da uyarıcıların etkisidir. Uzun nefes vermek vagus sinirini uyarıp nabzı düşürür.", "When your heart rate climbs well above resting without movement, it's usually stress hormones (adrenaline) or stimulants. Longer exhales stimulate the vagus nerve and lower your heart rate."),
                           veri: temel + [(L("Eşik üstü", "Above threshold"), sureYazi)])
            }
            return yap("otur-hafif", .bilgi, "heart.fill", 60,
                       baslik: L("Nabız biraz yüksek: \(bpm)", "Slightly elevated heart rate: \(bpm)"),
                       metin: L("Otururken normalden biraz yüksek. Az önce merdiven çıktıysan ya da kahve içtiysen normal; omuzlarını gevşet, birkaç derin nefes al. Birkaç dakikada inmesi beklenir.", "A little higher than usual for sitting. That's normal if you just took the stairs or had coffee—relax your shoulders and take a few deep breaths. It should settle in a few minutes."),
                       neden: L("Nabız gün içinde duruma göre değişir; birkaç dakikalık hafif yükselişler normaldir. Dikkat edilmesi gereken, hareketsizken uzun süre yüksek kalmasıdır.", "Heart rate shifts throughout the day; brief mild rises are normal. What matters is if it stays elevated for a long time while sitting still."),
                       veri: temel)
        }

        // Not at your Mac: likely moving
        let ad: String
        let metin: String
        let neden: String
        switch oran {
        case ..<0.6:
            ad = L("Hafif tempo (bölge 1)", "Light pace (zone 1)")
            metin = L("Isınma ve toparlanma temposu; rahatça konuşabilirsin, uzun süre devam edebilirsin.", "Warm-up and recovery pace; you can talk comfortably and keep going for a long time.")
            neden = L("Bu tempo dolaşımı açar ve toparlanmayı hızlandırır; yorulmadan uzun süre sürdürülebilir.", "This pace boosts circulation and speeds up recovery; you can sustain it for a long time without tiring.")
        case ..<0.7:
            ad = L("Yağ yakımı (bölge 2)", "Fat burn (zone 2)")
            metin = L("Dayanıklılığın en verimli geliştiği tempo. Burnundan nefes alıp konuşabiliyorsan doğru yerdesin; 30–45 dakika ideal.", "The best pace for building endurance. If you can breathe through your nose and talk, you're in the right spot; 30–45 minutes is ideal.")
            neden = L("Bu bölgede vücut enerjiyi ağırlıklı olarak yağdan karşılar ve kalp-damar dayanıklılığı en verimli burada gelişir; kondisyon programlarının temeli.", "In this zone your body burns mostly fat for energy and builds cardiovascular endurance most efficiently—it's the foundation of fitness training.")
        case ..<0.8:
            ad = L("Kondisyon (bölge 3)", "Cardio (zone 3)")
            metin = L("Orta-zor tempo, cümle kurmak zorlaşır. 20–30 dakika iyi; bittiğinde su iç.", "Moderate-to-hard pace; speaking in full sentences gets tough. 20–30 minutes is good; drink water when you finish.")
            neden = L("Aerobik kapasiteyi artırır ama yorgunluk da birikir; haftada birkaç kez yeterli.", "Builds aerobic capacity but also adds fatigue; a few times a week is enough.")
        case ..<0.9:
            ad = L("Eşik (bölge 4)", "Threshold (zone 4)")
            metin = L("Zor tempo; 3–5 dakikalık aralıklarla yap ve aralarda nabzın 120'nin altına inene kadar yürü.", "Hard pace; do it in 3–5 minute intervals and walk in between until your heart rate drops below 120.")
            neden = L("Laktat eşiği çevresi: hız ve dayanıklılığı geliştirir ama uzun sürdürülemez ve 48 saate kadar toparlanma ister.", "Around your lactate threshold: builds speed and endurance, but can't be held for long and needs up to 48 hours of recovery.")
        default:
            ad = L("Maksimum (bölge 5)", "Maximum (zone 5)")
            metin = L("Çok kısa sürdürülebilir; 1 dakikayı geçirme, sonra mutlaka yavaşla.", "Sustainable only very briefly; don't go past 1 minute, and be sure to slow down afterward.")
            neden = L("Maksimuma yakın tempo kısa sprintler içindir; uzun kalmak kalbi ve kasları aşırı zorlar.", "Near-max pace is for short sprints; staying there long puts excessive strain on your heart and muscles.")
        }
        return yap("hareket", oran >= 0.85 ? .dikkat : .bilgi, "figure.run", 70,
                   baslik: "\(ad): \(bpm) bpm", metin: metin, neden: neden,
                   veri: temel + [(L("Bölgede", "In zone"), sureYazi)])
    }

    private static func toparlanma(_ c: CanliNabiz, maks: Int, simdi: Date) -> Oneri? {
        guard let tepe = c.tepe, Double(tepe.bpm) >= Double(maks) * 0.7, let bpm = c.bpm else { return nil }
        let gecen = simdi.timeIntervalSince(tepe.tarih)
        if gecen >= 15 && gecen < 60 && bpm <= tepe.bpm - 5 {
            return yap("sogu", .bilgi, "figure.walk", 72,
                       baslik: L("Soğuma: zirve \(tepe.bpm) bpm", "Cool-down: peak \(tepe.bpm) bpm"),
                       metin: L("Aniden durma, 2–3 dakika yavaşça yürü. Bir dakika dolunca nabzının ne kadar düştüğünü burada göstereceğim.", "Don't stop abruptly—walk slowly for 2–3 minutes. After a minute, I'll show how much your heart rate dropped here."),
                       neden: L("Egzersizden sonra yavaş yürümek kanın kalbe dönüşünü kolaylaştırır ve baş dönmesini önler. İlk dakikadaki nabız düşüşü, kalbin toparlanma gücünün iyi bir göstergesidir.", "Walking slowly after exercise helps blood return to your heart and prevents dizziness. Your heart rate drop in the first minute is a good sign of your heart's recovery."),
                       veri: [(L("Zirve", "Peak"), "\(tepe.bpm) bpm"), (L("Şu an", "Now"), "\(bpm) bpm"), (L("Geçen", "Elapsed"), L("\(Int(gecen)) sn", "\(Int(gecen)) s"))])
        }
        guard gecen >= 60 && gecen <= 240, let v60 = c.deger(at: tepe.tarih.addingTimeInterval(60)) else { return nil }
        let dusus = tepe.bpm - v60
        guard dusus >= 8 else { return nil }
        let veri: [(String, String)] = [(L("Zirve", "Peak"), "\(tepe.bpm) bpm"), (L("1 dk sonra", "After 1 min"), "\(v60) bpm"), (L("Düşüş", "Drop"), "−\(dusus)")]
        let neden = L("Egzersiz bittikten sonraki ilk dakikada nabzın en az 12 vuruş düşmesi normal kabul edilir; düşüş ne kadar hızlıysa kalbin toparlanması o kadar iyidir. Tek ölçüm teşhis yerine geçmez, eğilime bak.", "A drop of at least 12 bpm in the first minute after exercise is considered normal; the faster the drop, the better your heart's recovery. A single reading isn't a diagnosis—watch the trend.")
        if dusus >= 20 {
            return yap("toparlanma", .iyi, "heart.circle.fill", 74,
                       baslik: L("Toparlanma çok iyi: 1 dakikada −\(dusus)", "Great recovery: −\(dusus) in 1 min"),
                       metin: L("Kalbin yükten hızla çıkıyor; bu iyi bir kondisyon işareti. Su iç ve esnemeyle bitir.", "Your heart bounces back quickly from effort—a good sign of fitness. Drink water and finish with a stretch."),
                       neden: neden, veri: veri)
        }
        if dusus >= 12 {
            return yap("toparlanma", .bilgi, "heart.circle", 74,
                       baslik: L("Normal toparlanma: 1 dakikada −\(dusus)", "Normal recovery: −\(dusus) in 1 min"),
                       metin: L("Beklenen aralıkta. Düzenli antrenmanla bu düşüş haftalar içinde artar.", "Within the expected range. With regular workouts, this drop grows over the coming weeks."),
                       neden: neden, veri: veri)
        }
        return yap("toparlanma", .dikkat, "heart.circle", 76,
                   baslik: L("Toparlanma yavaş: 1 dakikada −\(dusus)", "Slow recovery: −\(dusus) in 1 min"),
                   metin: L("Yürüyerek soğumaya devam et ve su iç; yorgunluk, sıcak ve susuzluk toparlanmayı yavaşlatır. Birkaç antrenmanda üst üste böyle çıkarsa bir doktora danış.", "Keep walking to cool down and drink water; fatigue, heat, and dehydration slow recovery. If this happens several workouts in a row, check with a doctor."),
                   neden: neden, veri: veri)
    }

    private static func yap(_ id: String, _ tur: Oneri.Tur, _ simge: String, _ oncelik: Int,
                            baslik: String, metin: String, neden: String, veri: [(String, String)]) -> Oneri {
        Oneri(id: id, tur: tur, konu: .simdi, simge: simge, baslik: baslik, metin: metin,
              neden: neden, veri: veri, oncelik: oncelik)
    }

    // MARK: At your Mac?

    static var bosSure: Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    // Count as sitting at your Mac if the keyboard or mouse was used in the last 2 minutes.
    static var macBasinda: Bool { bosSure < 120 }
}

// Continuous time at your Mac: an idle gap longer than 5 minutes counts as a break.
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

// MARK: Views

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
                        Text(k.ad.uppercased(with: Dil.yerel))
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
                    Button(hepsi ? L("Daha az göster", "Show less") : L("\(d.oneriler.count - 3) öneri daha · konulara göre", "\(d.oneriler.count - 3) more tips · by topic")) {
                        withAnimation(.smooth(duration: 0.25)) { hepsi.toggle() }
                    }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .semibold)).foregroundStyle(d.renk)
                }
                Spacer()
                Text(L("Ayrıntı için öneriye dokun", "Tap a tip for details")).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 7)
            Text(L("Genel bilgi amaçlıdır, tıbbi tavsiye değildir.", "For general information only, not medical advice."))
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
                        Text(L("CANLI NABIZ", "LIVE HEART RATE")).font(.system(size: 9, weight: .heavy)).foregroundStyle(o.renk)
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
