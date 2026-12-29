import Foundation
import SwiftUI

// Weather for the city in the settings file (Open-Meteo, no key required). If no city is set, no request is made and the row is hidden.
@MainActor
final class HavaDurumu: ObservableObject {
    static let shared = HavaDurumu()

    struct Anlik {
        let sicaklik: Double
        let hissedilen: Double
        let kod: Int
        let ruzgar: Double
    }

    struct Saatlik {
        let tarih: Date
        let sicaklik: Double
        let yagisOlasiligi: Int
        let kod: Int
    }

    @Published var anlik: Anlik?
    @Published var saatlik: [Saatlik] = []
    @Published var sonCekim: Date?

    private let adres: URL? = {
        guard let e = Ayar.simdi.latitude, let b = Ayar.simdi.longitude else { return nil }
        return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(e)&longitude=\(b)&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m&hourly=temperature_2m,precipitation_probability,weather_code&timezone=auto&forecast_days=2")
    }()
    private var zamanlayici: Timer?

    private init() {
        Task { await yenile() }
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 1800, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.yenile() }
        }
    }

    func yenile() async {
        guard let adres, let (data, cevap) = try? await URLSession.shared.data(from: adres),
              (cevap as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let c = j["current"] as? [String: Any] {
            anlik = Anlik(sicaklik: c["temperature_2m"] as? Double ?? 0,
                          hissedilen: c["apparent_temperature"] as? Double ?? 0,
                          kod: c["weather_code"] as? Int ?? 0,
                          ruzgar: c["wind_speed_10m"] as? Double ?? 0)
        }
        if let h = j["hourly"] as? [String: Any],
           let zamanlar = h["time"] as? [String],
           let sic = h["temperature_2m"] as? [Double],
           let yag = h["precipitation_probability"] as? [Any],
           let kod = h["weather_code"] as? [Int] {
            let f = DateFormatter()
            f.dateFormat = "yyyy-MM-dd'T'HH:mm"
            f.timeZone = (j["timezone"] as? String).flatMap { TimeZone(identifier: $0) } ?? .current
            saatlik = zamanlar.indices.compactMap { i in
                guard let d = f.date(from: zamanlar[i]), i < sic.count, i < kod.count else { return nil }
                return Saatlik(tarih: d, sicaklik: sic[i], yagisOlasiligi: (i < yag.count ? yag[i] as? Int : nil) ?? 0, kod: kod[i])
            }
        }
        sonCekim = Date()
    }

    // Tomorrow morning between 07:00 and 09:00 (commute hours).
    var yarinSabah: (sicaklik: Double, yagis: Int, kod: Int)? {
        let cal = Calendar.current
        guard let yarin = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())) else { return nil }
        let pencere = saatlik.filter {
            cal.isDate($0.tarih, inSameDayAs: yarin) && (7...9).contains(cal.component(.hour, from: $0.tarih))
        }
        guard !pencere.isEmpty else { return nil }
        let enKotu = pencere.max { $0.yagisOlasiligi < $1.yagisOlasiligi }!
        return (pencere.map(\.sicaklik).min() ?? 0, enKotu.yagisOlasiligi, enKotu.kod)
    }

    static func ad(_ kod: Int) -> String {
        switch kod {
        case 0: return L("Açık", "Clear")
        case 1: return L("Az bulutlu", "Mostly clear")
        case 2: return L("Parçalı bulutlu", "Partly cloudy")
        case 3: return L("Kapalı", "Overcast")
        case 45, 48: return L("Sisli", "Foggy")
        case 51, 53, 55, 56, 57: return L("Çiseleme", "Drizzle")
        case 61, 63, 80, 81: return L("Yağmurlu", "Rainy")
        case 65, 82: return L("Sağanak", "Heavy rain")
        case 66, 67: return L("Dondurucu yağmur", "Freezing rain")
        case 71, 73, 75, 77, 85, 86: return L("Karlı", "Snowy")
        case 95, 96, 99: return L("Gök gürültülü", "Thunderstorm")
        default: return L("Değişken", "Variable")
        }
    }

    static func simge(_ kod: Int, gece: Bool = false) -> String {
        switch kod {
        case 0: return gece ? "moon.stars.fill" : "sun.max.fill"
        case 1, 2: return gece ? "cloud.moon.fill" : "cloud.sun.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 80, 81, 66, 67: return "cloud.rain.fill"
        case 65, 82: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}

struct HavaSatiri: View {
    @ObservedObject var hava = HavaDurumu.shared

    var body: some View {
        if let a = hava.anlik {
            let saat = Calendar.current.component(.hour, from: Date())
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: HavaDurumu.simge(a.kod, gece: saat < 7 || saat >= 18))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 15))
                    Text("\(Int(a.sicaklik.rounded()))°")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                    Text([Ayar.simdi.city, HavaDurumu.ad(a.kod)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                if let y = hava.yarinSabah {
                    HStack(spacing: 4) {
                        Text(L("Yarın sabah", "Tomorrow morning")).font(.system(size: 10)).foregroundStyle(.tertiary)
                        Image(systemName: HavaDurumu.simge(y.kod)).symbolRenderingMode(.multicolor).font(.system(size: 11))
                        Text("\(Int(y.sicaklik.rounded()))°").font(.system(size: 11, weight: .semibold))
                        if y.yagis >= 30 {
                            Text(L("%\(y.yagis)", "\(y.yagis)%")).font(.system(size: 10, weight: .semibold)).foregroundStyle(Renk.oksijen)
                        }
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .camKart(vurgulu: false)
        }
    }
}
