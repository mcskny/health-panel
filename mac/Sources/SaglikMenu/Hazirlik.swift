import SwiftUI

// Hazırlık skoru kartı: sunucunun hesapladığı 0–100 puanı ve bileşenlerini gösterir.
struct HazirlikKarti: View {
    @ObservedObject var depo: SaglikDeposu

    static func renk(_ p: Int) -> Color {
        p >= 80 ? Renk.adim : p >= 65 ? Renk.oksijen : p >= 45 ? Renk.kalori : Renk.kalp
    }

    static func oneri(_ durum: String) -> String {
        switch durum {
        case "Hazırsın": return "Zor konu, yoğun antrenman ya da uzun çalışma için iyi gün."
        case "İyi": return "Normal tempoda devam; akşam erken yatmak yarını da iyi yapar."
        case "Orta": return "Ağır antrenman yerine hafif hareket; çalışmayı kısa bloklara böl."
        default: return "Vücut toparlanıyor: hafif yürüyüş, bol su ve erken yatış."
        }
    }

    static let bilesenler: [(String, String)] = [("hrv", "HRV"), ("dinlenme", "Gece nabzı"), ("sicaklik", "Gece sıcaklığı"), ("uyku", "Uyku süresi"),
                                                 ("kalite", "Uyku kalitesi"), ("yuk", "Dünkü yük")]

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

    static let hisler = ["Çok kötü", "Kötü", "Orta", "İyi", "Çok iyi"]
    @State private var gonderilen: Int?

    private func hisSatiri(_ o: Ogrenme?) -> some View {
        let secili = depo.bugun?.geri?["his"]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Bugün nasılsın?").font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if let o {
                    Text(o.etkin ? "sana göre ayarlı · \(o.geriGun) gün" : o.geriGun < o.gerekGun ? "öğreniyor · \(o.geriGun)/\(o.gerekGun) gün" : "öğreniyor · \(o.geriGun) gün")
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

    var body: some View {
        if let h = depo.bugun?.hazirlik {
            let r = Self.renk(h.puan)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    ZStack {
                        Halka(oran: Double(h.puan) / 100, renk: r, kalinlik: 9)
                        VStack(spacing: -2) {
                            Text("\(h.puan)").font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                            Text("toparlanma").font(.system(size: 9)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(h.durum).font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(r)
                        Text(Self.oneri(h.durum)).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                if let s = depo.bugun?.skor {
                    HStack(spacing: 8) {
                        puanKutusu("Uyku", s.uyku.map { "\($0)" }, "/100", s.uyku.map { Double($0) / 100 }, Renk.uyku)
                        puanKutusu("Yük", s.yuk.map { String(format: "%.1f", $0).replacingOccurrences(of: ".", with: ",") }, "/21",
                                   s.yuk.map { $0 / 21 }, Renk.kalori)
                        puanKutusu("Uyku borcu", s.borcDk.map(Bicim.sure), "", nil, Renk.kalp)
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
                hisSatiri(h.ogrenme)
                if h.kalibreGun < 4 {
                    Label("HRV, gece nabzı ve sıcaklık için kişisel taban oluşuyor (\(h.kalibreGun)/4 gün); skor şimdilik uyku ve yüke dayanıyor.",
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
