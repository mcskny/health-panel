import AppKit
import Charts
import SwiftUI

// Three open arcs in the style of Huawei Health: red Move (kcal), amber Steps, blue Sleep.
enum SaatRenk {
    static let kalori = Color(red: 1.0, green: 0.22, blue: 0.20)
    static let kaloriSon = Color(red: 1.0, green: 0.40, blue: 0.14)
    static let antrenman = Color(red: 1.0, green: 0.68, blue: 0.0)
    static let antrenmanSon = Color(red: 1.0, green: 0.86, blue: 0.18)
    static let aktifSaat = Color(red: 0.06, green: 0.56, blue: 1.0)
    static let aktifSaatSon = Color(red: 0.24, green: 0.80, blue: 1.0)
    static let karo = Color(red: 0.11, green: 0.11, blue: 0.12)
}

struct HalkaVeri: Identifiable {
    let id: String
    let simge: String
    let basRenk: Color
    let sonRenk: Color
    let oran: Double
}

struct UcHalka: View {
    let halkalar: [HalkaVeri]
    var cap: CGFloat = 128
    var kalinlik: CGFloat = 13
    var aralik: CGFloat = 3

    private let aciklik: Double = 0.75 // 270° arc, open at the bottom (135° -> 45°)
    private let baslangicAci: Double = 135.0
    @State private var carpan: Double = 0

    var body: some View {
        let rad = baslangicAci * .pi / 180.0
        ZStack {
            ForEach(Array(halkalar.enumerated()), id: \.element.id) { i, h in
                let pay = CGFloat(i) * (kalinlik + aralik)
                let yaricap = (cap - kalinlik) / 2 - pay
                let doluluk = min(max(h.oran, 0), 1) * carpan
                let ilerleme = aciklik * max(doluluk, 0.002)

                ZStack {
                    Circle()
                        .trim(from: 0, to: aciklik)
                        .stroke(h.basRenk.opacity(0.22), style: StrokeStyle(lineWidth: kalinlik, lineCap: .round))
                        .rotationEffect(.degrees(baslangicAci))

                    Circle()
                        .trim(from: 0, to: ilerleme)
                        .stroke(
                            AngularGradient(
                                gradient: Gradient(stops: [
                                    .init(color: h.basRenk, location: 0.0),
                                    .init(color: h.sonRenk, location: max(0.18, ilerleme)),
                                    .init(color: h.basRenk, location: 0.96),
                                    .init(color: h.basRenk, location: 1.0)
                                ]),
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: kalinlik, lineCap: .round)
                        )
                        .rotationEffect(.degrees(baslangicAci))
                }
                .padding(pay + kalinlik / 2)

                Image(systemName: h.simge)
                    .font(.system(size: max(6, kalinlik * 0.60), weight: .bold))
                    .foregroundStyle(.white)
                    .offset(x: yaricap * cos(rad), y: yaricap * sin(rad))
            }
        }
        .frame(width: cap, height: cap)
        .onAppear { withAnimation(.easeOut(duration: 0.8)) { carpan = 1 } }
    }
}

struct Karo<Icerik: View>: View {
    let baslik: String
    let simge: String
    let renk: Color
    @ViewBuilder let icerik: Icerik
    @State private var uzerinde = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: simge)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(renk)
                Text(baslik).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            icerik
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 104, alignment: .topLeading)
        .camKart(vurgulu: uzerinde)
        .scaleEffect(uzerinde ? 1.03 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: uzerinde)
        .onHover { uzerinde = $0 }
    }
}

struct BuyukDeger: View {
    let deger: String
    var birim: String? = nil
    var renk: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(deger)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(renk)
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.6)
            if let birim { Text(birim).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
        }
    }
}

// Hides the background siblings (NSVisualEffectView / NSGlassEffectView / popover frame) in the layers
// above the MenuBarExtra window content; does not go inside contentView.
struct SeffafPencere: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { uygula(v.window) }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async { uygula(nsView.window) }
    }

    private func uygula(_ pencere: NSWindow?) {
        guard let pencere, let icerik = pencere.contentView else { return }
        pencere.isOpaque = false
        pencere.backgroundColor = .clear
        pencere.hasShadow = false

        var cur: NSView = icerik
        while let ust = cur.superview {
            ust.wantsLayer = true
            ust.layer?.backgroundColor = NSColor.clear.cgColor
            ust.layer?.cornerRadius = 20
            ust.layer?.cornerCurve = .continuous
            ust.layer?.masksToBounds = true
            for alt in ust.subviews where alt !== cur {
                gizleArkaPlan(alt)
            }
            cur = ust
        }
        icerik.wantsLayer = true
        icerik.layer?.backgroundColor = NSColor.clear.cgColor
    }

    private func gizleArkaPlan(_ v: NSView) {
        let sinif = NSStringFromClass(type(of: v))
        if v is NSVisualEffectView
            || sinif.contains("Glass")
            || sinif.contains("Popover")
            || sinif.contains("Backdrop")
            || sinif.contains("Material")
            || sinif.contains("Background")
            || sinif.contains("Pocket") {
            v.isHidden = true
            return
        }
        v.layer?.backgroundColor = NSColor.clear.cgColor
        v.subviews.forEach(gizleArkaPlan)
    }
}
