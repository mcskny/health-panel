import SwiftUI

// Paneldeki kapsüllerin sırası ve görünürlüğü. Tek metin olarak saklanır: "hava,hazirlik,-trend" (eksi: kaldırılmış).
struct Duzen: Equatable {
    struct Parca: Identifiable, Equatable {
        let id: String
        let ad: String
        let simge: String
    }

    static let kapsuller = [Parca(id: "hava", ad: "Hava durumu", simge: "cloud.sun.fill"),
                            Parca(id: "baslik", ad: "Başlık ve tarih", simge: "textformat"),
                            Parca(id: "hazirlik", ad: "Toparlanma", simge: "bolt.heart.fill"),
                            Parca(id: "halka", ad: "Halkalar", simge: "circle.circle"),
                            Parca(id: "karolar", ad: "Karolar", simge: "square.grid.2x2.fill"),
                            Parca(id: "trend", ad: "Eğilim grafiği", simge: "chart.bar.fill"),
                            Parca(id: "antrenman", ad: "Antrenmanlar", simge: "figure.run"),
                            Parca(id: "canli", ad: "Canlı nabız uyarısı", simge: "waveform.path.ecg"),
                            Parca(id: "durum", ad: "Öneriler", simge: "lightbulb.fill")]
    static let karolar = [Parca(id: "adim", ad: "Adım", simge: "figure.walk"),
                          Parca(id: "uyku", ad: "Uyku", simge: "moon.fill"),
                          Parca(id: "nabiz", ad: "Nabız", simge: "heart.fill"),
                          Parca(id: "oksijen", ad: "Kan oksijeni", simge: "drop.fill"),
                          Parca(id: "mesafe", ad: "Mesafe", simge: "location.fill"),
                          Parca(id: "sicaklik", ad: "Bilek sıcaklığı", simge: "thermometer.medium")]

    let tumu: [Parca]
    private(set) var sira: [String]
    private(set) var gizli: Set<String>

    init(_ metin: String, tumu: [Parca]) {
        self.tumu = tumu
        sira = []
        gizli = []
        let bilinen = Set(tumu.map(\.id))
        for p in metin.split(separator: ",").map(String.init) {
            let ad = p.hasPrefix("-") ? String(p.dropFirst()) : p
            guard bilinen.contains(ad), !sira.contains(ad) else { continue }
            sira.append(ad)
            if p.hasPrefix("-") { gizli.insert(ad) }
        }
        // Yeni sürümde eklenen kapsül, varsayılan sıradaki komşusunun ardına görünür olarak girer.
        for (i, p) in tumu.enumerated() where !sira.contains(p.id) {
            let onceki = tumu[..<i].last { sira.contains($0.id) }
            sira.insert(p.id, at: onceki.flatMap { sira.firstIndex(of: $0.id) }.map { $0 + 1 } ?? 0)
        }
    }

    var metin: String { sira.map { gizli.contains($0) ? "-" + $0 : $0 }.joined(separator: ",") }
    var gorunen: [Parca] { sira.filter { !gizli.contains($0) }.compactMap(parca) }
    var kaldirilan: [Parca] { sira.filter(gizli.contains).compactMap(parca) }

    private func parca(_ id: String) -> Parca? { tumu.first { $0.id == id } }

    mutating func kaldir(_ id: String) { gizli.insert(id) }

    mutating func ekle(_ id: String) {
        gizli.remove(id)
        sira.removeAll { $0 == id }
        sira.append(id)
    }

    /// Görünen kapsüller arasında yer değiştirir; aradaki kaldırılmışlar hesaba katılmaz.
    mutating func tasi(_ id: String, _ yon: Int) {
        let g = gorunen.map(\.id)
        guard let i = g.firstIndex(of: id), g.indices.contains(i + yon),
              let a = sira.firstIndex(of: id), let b = sira.firstIndex(of: g[i + yon]) else { return }
        sira.swapAt(a, b)
    }
}

struct DuzenleKarti: View {
    @Binding var kapsulMetni: String
    @Binding var karoMetni: String
    let bitti: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Paneli düzenle").font(.system(size: 17, weight: .bold, design: .rounded))
                Spacer()
                Button("Varsayılan") { degistir { kapsulMetni = ""; karoMetni = "" } }
                    .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(.secondary)
                Button(action: bitti) {
                    Text("Bitti").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule(style: .continuous).fill(Renk.uyku.gradient))
                }
                .buttonStyle(.plain)
            }
            bolum("Kapsüller", metin: $kapsulMetni, tumu: Duzen.kapsuller)
            bolum("Karolar", metin: $karoMetni, tumu: Duzen.karolar)
        }
    }

    private func degistir(_ is_: () -> Void) { withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { is_() } }

    private func bolum(_ baslik: String, metin: Binding<String>, tumu: [Duzen.Parca]) -> some View {
        let d = Duzen(metin.wrappedValue, tumu: tumu)
        func uygula(_ f: (inout Duzen) -> Void) {
            var y = d
            f(&y)
            degistir { metin.wrappedValue = y.metin }
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text(baslik).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(d.gorunen) { p in
                HStack(spacing: 6) {
                    Image(systemName: p.simge).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 20)
                    Text(p.ad).font(.system(size: 12, weight: .medium))
                    Spacer()
                    dugme("chevron.up", "Yukarı taşı: \(p.ad)", kapali: p == d.gorunen.first) { uygula { $0.tasi(p.id, -1) } }
                    dugme("chevron.down", "Aşağı taşı: \(p.ad)", kapali: p == d.gorunen.last) { uygula { $0.tasi(p.id, 1) } }
                    dugme("minus.circle.fill", "Kaldır: \(p.ad)", renk: Renk.kalp) { uygula { $0.kaldir(p.id) } }
                }
                .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(0.07)))
            }
            ForEach(d.kaldirilan) { p in
                HStack(spacing: 6) {
                    Image(systemName: p.simge).font(.system(size: 12)).frame(width: 20)
                    Text(p.ad).font(.system(size: 12))
                    Spacer()
                    dugme("plus.circle.fill", "Geri ekle: \(p.ad)", renk: Renk.adim) { uygula { $0.ekle(p.id) } }
                }
                .foregroundStyle(.tertiary)
                .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 4)
            }
        }
        .padding(12)
        .camKart(vurgulu: false)
    }

    private func dugme(_ simge: String, _ aciklama: String, renk: Color = .primary, kapali: Bool = false, _ is_: @escaping () -> Void) -> some View {
        Button(action: is_) {
            Image(systemName: simge).font(.system(size: 13, weight: .semibold)).foregroundStyle(renk)
                .frame(width: 26, height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(kapali).opacity(kapali ? 0.2 : 1)
        .help(aciklama).accessibilityLabel(aciklama)
    }
}
