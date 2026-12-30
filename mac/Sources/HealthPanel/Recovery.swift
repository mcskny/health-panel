import SwiftUI

// Recovery score card: shows the 0–100 score calculated by the server and its components.
struct HazirlikKarti: View {
    @ObservedObject var depo: SaglikDeposu

    static func renk(_ p: Int) -> Color {
        p >= 80 ? Renk.adim : p >= 65 ? Renk.oksijen : p >= 45 ? Renk.kalori : Renk.kalp
    }

    /// Shown name of the status word sent by the server.
    static func durumAdi(_ d: String) -> String {
        switch d {
        case "Hazırsın": return L("Hazırsın", "Ready")
        case "İyi": return L("İyi", "Good")
        case "Orta": return L("Orta", "Fair")
        default: return L("Dinlenme günü", "Rest day")
        }
    }

    static func oneri(_ durum: String) -> String {
        switch durum {
        case "Hazırsın": return L("Zor konu, yoğun antrenman ya da uzun çalışma için iyi gün.", "Good day for a hard topic, intense workout, or long work session.")
        case "İyi": return L("Normal tempoda devam; akşam erken yatmak yarını da iyi yapar.", "Keep a normal pace; going to bed early tonight helps tomorrow too.")
        case "Orta": return L("Ağır antrenman yerine hafif hareket; çalışmayı kısa bloklara böl.", "Go for light movement instead of heavy training; break work into short blocks.")
        default: return L("Vücut toparlanıyor: hafif yürüyüş, bol su ve erken yatış.", "Your body is recovering: light walk, plenty of water, and an early bedtime.")
        }
    }

    static var bilesenler: [(String, String)] { [("hrv", "HRV"), ("dinlenme", L("Gece nabzı", "Night heart rate")), ("sicaklik", L("Gece sıcaklığı", "Night temperature")), ("uyku", L("Uyku süresi", "Sleep duration")),
                                                 ("kalite", L("Uyku kalitesi", "Sleep quality")), ("yuk", L("Dünkü yük", "Yesterday's strain"))] }

    private func puanKutusu(_ ad: String, _ deger: String?, _ birim: String, _ oran: Double?, _ renk: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(ad).font(.system(size: 10)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(deger ?? "–").font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                Text(birim).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule(style: .continuous).fill(.primary.opacity(oran == nil ? 0 : 0.08))
                    if let oran {
                        Capsule(style: .continuous).fill(renk.gradient).frame(width: max(geo.size.width * min(oran, 1), 4))
                    }
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static var hisler: [String] { [L("Çok kötü", "Very bad"), L("Kötü", "Bad"), L("Orta", "Okay"), L("İyi", "Good"), L("Çok iyi", "Very good")] }
    @State private var gonderilen: Int?

    private func hisSatiri(_ o: Ogrenme?) -> some View {
        let secili = depo.bugun?.geri?["his"]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L("Bugün nasılsın?", "How are you feeling today?")).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if let o {
                    Text(o.etkin ? L("sana göre ayarlı · \(o.geriGun) gün", "tuned to you · \(o.geriGun) days") : o.geriGun < o.gerekGun ? L("öğreniyor · \(o.geriGun)/\(o.gerekGun) gün", "learning · \(o.geriGun)/\(o.gerekGun) days") : L("öğreniyor · \(o.geriGun) gün", "learning · \(o.geriGun) days"))
                        .font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
            HStack(spacing: 5) {
                ForEach(1...5, id: \.self) { i in
                    Button {
                        gonderilen = i
                        Task { await depo.hisGonder(i); gonderilen = nil }
                    } label: {
                        Text(Self.hisler[i - 1]).font(.system(size: 10, weight: secili == i ? .bold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(secili == i ? AnyShapeStyle(Self.renk(i * 20 - 10).opacity(0.45)) : AnyShapeStyle(.primary.opacity(gonderilen == i ? 0.2 : 0.07))))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(gonderilen != nil)
                }
            }
        }
    }

    /// Today's score, or the last one of the past week: after midnight there is no new score until the night's sleep arrives.
    private var gun: Gun? { depo.son7.last { $0.hazirlik != nil } }

    private func eskiYazisi(_ g: Gun) -> String {
        let dun = depo.son7.dropLast().last?.gun == g.gun
        let ad = dun ? L("Dünün puanı", "Yesterday's score") : L("Son puan: \(Tarih.uzunGun.string(from: g.tarih))", "Last score: \(Tarih.uzunGun.string(from: g.tarih))")
        return ad + L(" · bugünkü, uykun gelince çıkar", " · today's appears once your sleep arrives")
    }

    var body: some View {
        if let g = gun, let h = g.hazirlik {
            let bugunku = g.gun == depo.bugun?.gun
            let r = Self.renk(h.puan)
            VStack(alignment: .leading, spacing: 12) {
                if !bugunku {
                    Label(eskiYazisi(g), systemImage: "moon.zzz.fill").font(.system(size: 10)).foregroundStyle(.secondary)
                }
                HStack(spacing: 16) {
                    ZStack {
                        Halka(oran: Double(h.puan) / 100, renk: r, kalinlik: 9)
                        VStack(spacing: -2) {
                            Text("\(h.puan)").font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                            Text(L("toparlanma", "recovery")).font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Self.durumAdi(h.durum)).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(r)
                        Text(Self.oneri(h.durum)).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                if let s = g.skor {
                    HStack(spacing: 8) {
                        puanKutusu(L("Uyku", "Sleep"), s.uyku.map { "\($0)" }, "/100", s.uyku.map { Double($0) / 100 }, Renk.uyku)
                        puanKutusu(L("Yük", "Strain"), s.yuk.map { String(format: "%.1f", $0).ondalik }, "/21",
                                   s.yuk.map { $0 / 21 }, Renk.kalori)
                        puanKutusu(L("Uyku borcu", "Sleep debt"), s.borcDk.map(Bicim.sure), "", nil, Renk.kalp)
                    }
                }
                VStack(spacing: 6) {
                    ForEach(Self.bilesenler, id: \.0) { k, ad in
                        HStack(spacing: 8) {
                            Text(ad).font(.system(size: 10)).foregroundStyle(.secondary).frame(width: 92, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule(style: .continuous).fill(.primary.opacity(0.08))
                                    if let v = h.bilesen[k] {
                                        Capsule(style: .continuous).fill(Self.renk(v).gradient)
                                            .frame(width: max(geo.size.width * Double(v) / 100, 4))
                                    }
                                }
                            }
                            .frame(height: 5)
                            Text(h.bilesen[k].map { "\($0)" } ?? "–")
                                .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                                .frame(width: 24, alignment: .trailing)
                        }
                    }
                }
                if bugunku { hisSatiri(h.ogrenme) }
                if h.kalibreGun < 4 {
                    Label(L("HRV, gece nabzı ve sıcaklık için kişisel taban oluşuyor (\(h.kalibreGun)/4 gün); skor şimdilik uyku ve yüke dayanıyor.", "Building a personal baseline for HRV, night heart rate, and temperature (\(h.kalibreGun)/4 days); the score is based on sleep and strain for now."),
                          systemImage: "hourglass")
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .camKart(vurgulu: false)
        }
    }
}
