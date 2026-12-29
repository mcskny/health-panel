import AppKit
import SwiftUI

@main
struct HealthPanelApp: App {
    // Objects are only held here, not observed: per-second heart rate changes shouldn't redraw
    // the entire scene (and panel), so observation happens in child views.
    @State private var depo = SaglikDeposu()
    @State private var canli = CanliNabiz.shared
    @State private var masa = MasaBasi()

    init() {
        umask(0o077)   // cached health data and logs are for this user only
        let a = CommandLine.arguments
        if a.count >= 2, a[1] == "--mesajlar" {
            Onizleme.mesajlar()
            exit(0)
        }
        if a.count >= 4, a[1] == "--onizleme" {
            Onizleme.calistir(girdi: a[2], cikti: a[3])
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            Panel(depo: depo, canli: canli, masa: masa)
        } label: {
            MenuEtiketi(depo: depo, canli: canli)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuEtiketi: View {
    @ObservedObject var depo: SaglikDeposu
    @ObservedObject var canli: CanliNabiz

    var body: some View {
        if canli.yuksek, let bpm = canli.bpm {
            Image(nsImage: KalpEtiketi.ciz(bpm: bpm, faz: canli.faz))
        } else {
            HStack(spacing: 3) {
                Image(systemName: "figure.walk")
                if !depo.menuYazisi.isEmpty { Text(depo.menuYazisi) }
            }
        }
    }
}

@MainActor
enum Onizleme {
    // Prints which tips appear at different times of day using demo data (rule test).
    static func mesajlar() {
        camKullan = false
        let depo = SaglikDeposu(ornek: Demo.ozet())
        let cal = Calendar.current
        for (s, dk) in [(3, 0), (8, 25), (14, 55), (19, 10), (22, 40)] {
            let t = cal.date(bySettingHour: s, minute: 30, second: 0, of: Date())!
            let d = Ozetleyici.gunluk(depo: depo, simdi: t, masaDk: dk)
            print("== \(s):30, desk \(dk) min → \(d.baslik) [\(d.altBaslik)]")
            for o in d.oneriler { print("   [\(o.oncelik)] \(o.id): \(o.baslik) · \(o.veri.count) data") }
        }
    }

    static func calistir(girdi: String, cikti: String) {
        guard let ozet = girdi == "demo" ? Demo.ozet() : FileManager.default.contents(atPath: girdi).flatMap({ try? SaglikDeposu.coz($0) }) else {
            print("could not read sample data"); return
        }
        camKullan = false
        let depo = SaglikDeposu(ornek: ozet)
        if Ayar.simdi.latitude != nil {   // include the weather row in the rendered image too
            let son = Date().addingTimeInterval(8)
            while HavaDurumu.shared.anlik == nil && Date() < son { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        }
        let gorunum = Panel(depo: depo, onizleme: true, duzenleniyor: CommandLine.arguments.contains("--duzenle"))
            .background(Color(red: 0.11, green: 0.11, blue: 0.13))
            .environment(\.colorScheme, .dark)
        let r = ImageRenderer(content: gorunum)
        r.scale = 2
        guard let img = r.nsImage, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            print("could not render"); return
        }
        try? png.write(to: URL(fileURLWithPath: cikti))
        print("wrote \(cikti)")
    }
}

enum KalpEtiketi {
    static let kirmizi = NSColor(red: 1.0, green: 0.18, blue: 0.30, alpha: 1)

    // Menu bar labels are drawn monochrome; generates a non-template image for a colored heart.
    // faz 0 = white and small, 1 = red and large; intermediate values give a smooth transition.
    @MainActor private static var onbellek: [String: NSImage] = [:]

    @MainActor
    static func ciz(bpm: Int, faz: Double) -> NSImage {
        let anahtar = "\(bpm)-\(faz)"
        if let hazir = onbellek[anahtar] { return hazir }
        if onbellek.count > 400 { onbellek.removeAll() }
        let img = yap(bpm: bpm, faz: faz)
        onbellek[anahtar] = img
        return img
    }

    private static func yap(bpm: Int, faz: Double) -> NSImage {
        let f = CGFloat(min(max(faz, 0), 1))
        let renk = NSColor.white.blended(withFraction: f, of: kirmizi) ?? .white
        let boy: CGFloat = 12 + 3.5 * f
        let yazi = NSAttributedString(string: " \(bpm)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white.blended(withFraction: f * 0.85, of: kirmizi) ?? .white,
        ])
        let kalp = NSImage(systemSymbolName: "heart.fill", accessibilityDescription: L("nabız", "heart rate"))!
            .withSymbolConfiguration(.init(pointSize: boy, weight: .bold).applying(.init(paletteColors: [renk])))!
        let genislik = 18 + yazi.size().width
        let img = NSImage(size: NSSize(width: genislik, height: 18), flipped: false) { _ in
            let k = kalp.size
            kalp.draw(in: NSRect(x: (18 - k.width) / 2, y: (18 - k.height) / 2, width: k.width, height: k.height))
            yazi.draw(at: NSPoint(x: 17, y: (18 - yazi.size().height) / 2))
            return true
        }
        img.isTemplate = false
        return img
    }
}
