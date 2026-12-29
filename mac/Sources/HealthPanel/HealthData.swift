import Foundation
import SwiftUI

struct Ozet: Codable {
    var olusturma: String
    var kayitVar: Bool
    var gunler: [Gun]
}

struct NabizNokta: Codable, Hashable {
    var t: String
    var v: Int
}

struct Hazirlik: Codable, Hashable {
    var puan: Int
    var durum: String
    var bilesen: [String: Int]
    var kalibreGun: Int
    var ogrenme: Ogrenme? = nil
}

// State of learning the weights from feedback (model() in score.py on the server).
struct Ogrenme: Codable, Hashable {
    var geriGun: Int
    var gerekGun: Int
    var etkin: Bool
}

// From score.py: sleep 0–100, strain 0–21 (estimated from calories), sleep debt and nightly need (min).
struct Skor: Codable, Hashable {
    var uyku: Int?
    var ihtiyacDk: Int?
    var yuk: Double?
    var borcDk: Int?
}

struct SicaklikNokta: Codable, Hashable {
    var t: String
    var v: Double
}

struct Antrenman: Codable, Hashable {
    var tur: String
    var bas: String?
    var dk: Int
    var km: Double?
    var nabiz: Int?
}

extension Antrenman {
    static func ad(_ tur: String) -> String {
        let s = tur.lowercased()
        if Dil.en { return s == "high intensity interval training" ? "HIIT" : s.capitalized(with: Dil.yerel) }
        let sozluk = ["walking": "Yürüyüş", "running": "Koşu", "biking": "Bisiklet", "cycling": "Bisiklet",
                      "swimming pool": "Havuzda yüzme", "swimming open water": "Açık suda yüzme", "hiking": "Doğa yürüyüşü",
                      "strength training": "Kuvvet antrenmanı", "weightlifting": "Ağırlık", "yoga": "Yoga",
                      "elliptical": "Eliptik", "rowing machine": "Kürek makinesi", "stair climbing": "Merdiven",
                      "high intensity interval training": "HIIT", "football american": "Amerikan futbolu",
                      "soccer": "Futbol", "basketball": "Basketbol", "badminton": "Badminton", "table tennis": "Masa tenisi",
                      "running treadmill": "Koşu bandı", "biking stationary": "Sabit bisiklet", "other workout": "Antrenman"]
        return sozluk[s] ?? s.capitalized(with: Locale(identifier: "tr_TR"))
    }
}

struct Gun: Codable, Identifiable {
    var gun: String
    var adim: Int?
    var adimSaatlik: [Int]?
    var mesafeKm: Double?
    var aktifKcal: Int?
    var toplamKcal: Int?
    var uykuDk: Int?
    var uykuBas: String?
    var uykuBit: String?
    var uykuEvre: [String: Int]?
    var nabizOrt: Int?
    var nabizMin: Int?
    var nabizMax: Int?
    var nabizSeri: [NabizNokta]?
    var dinlenme: Int?
    var hrv: Int?
    var spo2: Int?
    var antrenman: [Antrenman]?
    var kilo: Double?
    var hazirlik: Hazirlik?
    var skor: Skor?
    var geri: [String: Int]? = nil
    var hrvGece: Double?
    var kat: Int?
    var aktifDk: Int?
    var aktifEsik: Int?
    var sicaklik: Double?
    var sicaklikMin: Double?
    var sicaklikMax: Double?
    var sicaklikSeri: [SicaklikNokta]?

    var id: String { gun }

    var tarih: Date {
        Tarih.gun.date(from: gun) ?? Date()
    }

    var kisaAd: String {
        Tarih.kisaGun.string(from: tarih)
    }
}

enum Tarih {
    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    static let isoSade = ISO8601DateFormatter()

    static func coz(_ s: String?) -> Date? {
        guard let s else { return nil }
        return iso.date(from: s) ?? isoSade.date(from: s)
    }

    static let gun: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "Europe/Istanbul")
        return f
    }()

    private static func bicimci(_ bicim: String, _ yerel: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: yerel)
        f.dateFormat = bicim
        return f
    }

    private static let kisaTr = bicimci("EEEEE", "tr_TR"), kisaEn = bicimci("EEEEE", "en_US")
    private static let uzunTr = bicimci("d MMMM EEEE", "tr_TR"), uzunEn = bicimci("EEEE, MMMM d", "en_US")
    static var kisaGun: DateFormatter { Dil.en ? kisaEn : kisaTr }
    static var uzunGun: DateFormatter { Dil.en ? uzunEn : uzunTr }

    static let saat: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()
}

enum Bicim {
    static func sayi(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Dil.yerel
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    static func kisa(_ n: Int) -> String {
        n >= 10_000 ? L(String(format: "%.1fB", Double(n) / 1000).ondalik, String(format: "%.1fk", Double(n) / 1000)) : sayi(n)
    }

    static func sure(_ dk: Int) -> String {
        let s = dk / 60, d = dk % 60
        return s > 0 ? L("\(s) sa \(d) dk", "\(s) h \(d) min") : L("\(d) dk", "\(d) min")
    }
}

@MainActor
final class SaglikDeposu: ObservableObject {
    @Published var ozet: Ozet?
    @Published var hata: String?
    @Published var yukleniyor = false
    @Published var sonCekim: Date?
    @AppStorage("adimHedefi") var adimHedefi = 10_000
    @AppStorage("uykuHedefiDk") var uykuHedefiDk = 480
    @AppStorage("kaloriHedefi") var kaloriHedefi = 270
    @AppStorage("antrenmanHedefiDk") var antrenmanHedefiDk = 25
    @AppStorage("aktifSaatHedefi") var aktifSaatHedefi = 12
    @AppStorage("demo") var demo = false {
        didSet { Task { await yenile() } }
    }

    private var zamanlayici: Timer?

    var bugun: Gun? { ozet?.gunler.last }
    var son7: [Gun] { Array((ozet?.gunler ?? []).suffix(7)) }
    var son30: [Gun] { ozet?.gunler ?? [] }

    var sonUyku: Gun? {
        if let b = bugun, b.uykuDk != nil { return b }
        return ozet?.gunler.last(where: { $0.uykuDk != nil })
    }

    var menuYazisi: String {
        guard let a = bugun?.adim else { return "" }
        return Bicim.kisa(a)
    }

    private var onbellekYolu: URL {
        let k = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SaglikMenu")
        try? FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
        return k.appendingPathComponent("ozet.json")
    }

    static func coz(_ data: Data) throws -> Ozet {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(Ozet.self, from: data)
    }

    init(ornek: Ozet? = nil) {
        if let ornek {
            ozet = ornek
            sonCekim = Date()
            return
        }
        if let data = try? Data(contentsOf: onbellekYolu), let o = try? Self.coz(data) {
            ozet = o
        }
        Task { await yenile() }
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.yenile() }
        }
    }

    func yenile() async {
        if demo {
            ozet = Demo.ozet()
            sonCekim = Date()
            hata = nil
            return
        }
        guard !yukleniyor else { return }
        guard var istek = Ayar.simdi.istek("/summary?days=30") else {
            hata = L("Ayar dosyası eksik: \(Ayar.yol)", "Settings file missing: \(Ayar.yol)")
            return
        }
        yukleniyor = true
        defer { yukleniyor = false }
        istek.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, cevap) = try await Ayar.oturum.data(for: istek)
            guard (cevap as? HTTPURLResponse)?.statusCode == 200 else {
                hata = L("Sunucu \((cevap as? HTTPURLResponse)?.statusCode ?? 0) döndü", "Server returned \((cevap as? HTTPURLResponse)?.statusCode ?? 0)")
                return
            }
            ozet = try Self.coz(data)
            try? data.write(to: onbellekYolu)
            sonCekim = Date()
            hata = nil
        } catch {
            hata = L("Bağlanılamadı", "Could not connect")
        }
    }

    /// How you feel today (1–5): used to fit the score to you.
    func hisGonder(_ deger: Int) async {
        guard !demo, let g = bugun?.gun, var istek = Ayar.simdi.istek("/feedback") else { return }
        istek.httpMethod = "POST"
        istek.httpBody = try? JSONSerialization.data(withJSONObject: ["gun": g, "kaynak": "his", "deger": deger])
        guard let (_, cevap) = try? await Ayar.oturum.data(for: istek), (cevap as? HTTPURLResponse)?.statusCode == 200 else {
            hata = L("Cevap kaydedilemedi", "Could not save your answer")
            return
        }
        await yenile()
    }

    func notuAc() {
        guard let g = bugun?.gun, let klasor = Ayar.simdi.notesFolder else { return }
        let k = URL(fileURLWithPath: NSString(string: klasor).expandingTildeInPath)
        // The day comes from the server; only a plain date may become a file name.
        let tarih = g.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
        let yol = k.appendingPathComponent("\(g).md")
        NSWorkspace.shared.open(tarih && FileManager.default.fileExists(atPath: yol.path) ? yol : k)
    }
}

enum Renk {
    static let adim = Color(red: 0.30, green: 0.85, blue: 0.55)
    static let uyku = Color(red: 0.48, green: 0.45, blue: 0.98)
    static let kalp = Color(red: 1.0, green: 0.33, blue: 0.40)
    static let kalori = Color(red: 1.0, green: 0.62, blue: 0.25)
    static let oksijen = Color(red: 0.25, green: 0.72, blue: 1.0)

    static func evre(_ ad: String) -> Color {
        switch ad {
        case "derin": return Color(red: 0.32, green: 0.25, blue: 0.85)
        case "hafif": return Color(red: 0.55, green: 0.55, blue: 1.0)
        case "REM": return Color(red: 0.35, green: 0.80, blue: 0.95)
        case "uyanık", "yatakta uyanık": return Color(red: 1.0, green: 0.65, blue: 0.35)
        default: return Color.gray
        }
    }

    static let evreSirasi = ["derin", "hafif", "REM", "uyku", "uyanık", "yatakta uyanık", "yatak dışı", "bilinmiyor", "diger"]
}
