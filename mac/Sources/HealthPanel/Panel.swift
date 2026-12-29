import Charts
import SwiftUI

struct Kart<Icerik: View>: View {
    let baslik: String
    let simge: String
    let renk: Color
    var sag: String? = nil
    @ViewBuilder let icerik: Icerik

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: simge).foregroundStyle(renk).font(.system(size: 12, weight: .semibold))
                Text(baslik).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                if let sag { Text(sag).font(.system(size: 11)).foregroundStyle(.tertiary) }
            }
            icerik
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .camKart(vurgulu: uzerinde)
        .scaleEffect(uzerinde ? 1.012 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: uzerinde)
        .onHover { uzerinde = $0 }
    }

    @State private var uzerinde = false
}

nonisolated(unsafe) var camKullan = true

extension View {
    // Inner cards: drawn as translucent, specular-edged glass sub-tiles like Control Center modules
    // without glass-on-glass (double refraction) inside the single root Liquid Glass panel.
    @ViewBuilder
    func camKart(vurgulu: Bool) -> some View {
        self.modifier(IcCamKaroModifier(vurgulu: vurgulu))
    }

    @ViewBuilder
    func kokCam(seffaf: Bool, sekil: RoundedRectangle) -> some View {
        if #available(macOS 26.0, *), camKullan {
            self.glassEffect(seffaf ? .clear.tint(Color.black.opacity(0.14)) : .regular, in: sekil)
        } else {
            self.background(sekil.fill(seffaf ? .ultraThinMaterial : .regularMaterial))
                .overlay(sekil.strokeBorder(.primary.opacity(0.14), lineWidth: 0.8))
        }
    }

    @ViewBuilder
    func camKap(aralik: CGFloat) -> some View {
        self
    }
}

private struct IcCamKaroModifier: ViewModifier {
    let vurgulu: Bool
    @Environment(\.colorScheme) private var renkSemasi

    func body(content: Content) -> some View {
        let koyu = renkSemasi == .dark
        let sekil = RoundedRectangle(cornerRadius: 17, style: .continuous)
        content
            .background(
                ZStack {
                    sekil.fill(
                        koyu
                            ? Color.white.opacity(vurgulu ? 0.065 : 0.038)
                            : Color.white.opacity(vurgulu ? 0.44 : 0.30)
                    )
                    sekil.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(koyu ? (vurgulu ? 0.09 : 0.055) : 0.32),
                                Color.clear
                            ],
                            startPoint: .top,
                            endPoint: .center
                        )
                    )
                }
            )
            .overlay(
                sekil.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(koyu ? (vurgulu ? 0.28 : 0.18) : (vurgulu ? 0.62 : 0.48)),
                            Color.white.opacity(koyu ? 0.04 : 0.10)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: vurgulu ? 0.9 : 0.65
                )
            )
    }
}

struct YukseklikAnahtari: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct Halka: View {
    let oran: Double
    let renk: Color
    var kalinlik: CGFloat = 12
    var tasma = true

    var body: some View {
        ZStack {
            Circle().stroke(renk.opacity(0.18), lineWidth: kalinlik)
            Circle()
                .trim(from: 0, to: min(gorunen, 1))
                .stroke(gorunen >= 1
                        ? AnyShapeStyle(renk)
                        : AnyShapeStyle(AngularGradient(colors: [renk.opacity(0.75), renk], center: .center,
                                                        startAngle: .degrees(0), endAngle: .degrees(360 * max(gorunen, 0.01)))),
                        style: StrokeStyle(lineWidth: kalinlik, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if tasma && gorunen > 1 {
                Circle()
                    .trim(from: 0, to: min(gorunen - 1, 1))
                    .stroke(renk.opacity(0.55), style: StrokeStyle(lineWidth: kalinlik / 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(kalinlik)
            }
        }
        .onAppear { withAnimation(.easeOut(duration: 0.9)) { gorunen = oran } }
        .onChange(of: oran) { _, y in withAnimation(.spring(response: 0.6)) { gorunen = y } }
    }

    @State private var gorunen: Double = 0
}

struct Deger: View {
    let simge: String
    let renk: Color
    let deger: String
    let etiket: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: simge)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(renk)
                .frame(width: 22, height: 22)
                .background(Circle().fill(renk.opacity(0.16)))
            VStack(alignment: .leading, spacing: 0) {
                Text(deger).font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(etiket).font(.system(size: 10)).foregroundStyle(.secondary)
            }
        }
    }
}

struct BosDurum: View {
    let yazi: String
    var body: some View {
        Label(yazi, systemImage: "clock.arrow.circlepath").font(.system(size: 12)).foregroundStyle(.tertiary).frame(maxWidth: .infinity, minHeight: 26)
    }
}

struct Panel: View {
    @ObservedObject var depo: SaglikDeposu

    var canli: CanliNabiz? = nil
    var masa: MasaBasi? = nil
    var onizleme = false
    @State var duzenleniyor = false
    @AppStorage("kapsulDuzeni") private var kapsulDuzeni = ""
    @AppStorage("karoDuzeni") private var karoDuzeni = ""
    @State private var icerikYuksekligi: CGFloat = 640
    @State private var seciliZaman: Date?
    @AppStorage("camSeffaf") private var camSeffaf = true
    @AppStorage("language") private var dil = "en"

    var body: some View {
        if onizleme {
            icerik
        } else {
            let panelSekil = RoundedRectangle(cornerRadius: 20, style: .continuous)
            let maks = (NSScreen.main?.visibleFrame.height ?? 900) - 32
            ScrollView(.vertical, showsIndicators: false) {
                icerik.background(GeometryReader { g in Color.clear.preference(key: YukseklikAnahtari.self, value: g.size.height) })
            }
            .scrollDisabled(icerikYuksekligi <= maks)
            .frame(width: 392, height: min(icerikYuksekligi, maks))
            .clipShape(panelSekil)
            .kokCam(seffaf: camSeffaf, sekil: panelSekil)
            .onPreferenceChange(YukseklikAnahtari.self) { y in
                if y > 0 { icerikYuksekligi = y }
            }
            .background(SeffafPencere())
        }
    }

    var icerik: some View {
        VStack(spacing: 12) {
            if duzenleniyor {
                DuzenleKarti(kapsulMetni: $kapsulDuzeni, karoMetni: $karoDuzeni) { withAnimation(.smooth) { duzenleniyor = false } }
            } else {
                ForEach(Duzen(kapsulDuzeni, tumu: Duzen.kapsuller).gorunen) { kapsul($0.id) }
            }
            alt
        }
        .padding(14)
        .frame(width: 392)
        .camKap(aralik: 12)
        .id(dil)
        .animation(.smooth(duration: 0.35), value: depo.ozet?.olusturma)
    }

    @ViewBuilder
    func kapsul(_ id: String) -> some View {
        switch id {
        case "hava": HavaSatiri()
        case "baslik": ust
        case "hazirlik": HazirlikKarti(depo: depo)
        case "halka": halkaKarti
        case "karolar": karolar
        case "trend": TrendKarti(depo: depo)
        case "antrenman": if let a = depo.bugun?.antrenman, !a.isEmpty { antrenmanKarti(a) }
        case "canli": if let canli { CanliUyariKarti(canli: canli, depo: depo) }
        case "durum": if let masa { MasaliDurumKarti(depo: depo, masa: masa) } else { DurumKarti(depo: depo) }
        default: EmptyView()
        }
    }

    var ust: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Sağlık", "Health")).font(.system(size: 20, weight: .bold, design: .rounded))
                Text(Tarih.uzunGun.string(from: Date())).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Button { Task { await depo.yenile(); await HavaDurumu.shared.yenile() } } label: {
                Image(systemName: "arrow.clockwise")
                    .rotationEffect(.degrees(depo.yukleniyor ? 360 : 0))
                    .animation(depo.yukleniyor ? .linear(duration: 1).repeatForever(autoreverses: false) : .default, value: depo.yukleniyor)
            }
            .buttonStyle(.plain).foregroundStyle(.secondary).help(L("Yenile", "Refresh"))
        }
    }

    var aktifSaat: Int? {
        depo.bugun?.adimSaatlik.map { $0.filter { $0 >= 100 }.count }
    }

    // Yellow ring: heart-rate-based active minutes (computed by the server); otherwise logged workout duration.
    var antrenmanDk: Int {
        max(depo.bugun?.aktifDk ?? 0, (depo.bugun?.antrenman ?? []).reduce(0) { $0 + $1.dk })
    }

    var halkaKarti: some View {
        let g = depo.bugun
        let u = depo.sonUyku
        let kcal = g?.aktifKcal ?? 0
        let adim = g?.adim ?? 0
        let uykuDk = u?.uykuDk
        let uykuHedefSa = max(1, depo.uykuHedefiDk / 60)
        let satirlar: [(String, String, Color, Color, Color, Double, String)] = [
            (L("Hareket", "Move"), "flame.fill", SaatRenk.kalori, SaatRenk.kaloriSon,
             Color(red: 1.0, green: 0.42, blue: 0.34),
             Double(kcal) / Double(max(depo.kaloriHedefi, 1)),
             "\(kcal)/\(depo.kaloriHedefi) kcal"),
            (L("Adım", "Steps"), "figure.walk", SaatRenk.antrenman, SaatRenk.antrenmanSon,
             Color(red: 1.0, green: 0.82, blue: 0.24),
             Double(adim) / Double(max(depo.adimHedefi, 1)),
             "\(Bicim.sayi(adim))/\(Bicim.sayi(depo.adimHedefi))"),
            (L("Uyku", "Sleep"), "moon.fill", SaatRenk.aktifSaat, SaatRenk.aktifSaatSon,
             Color(red: 0.34, green: 0.78, blue: 1.0),
             Double(uykuDk ?? 0) / Double(max(depo.uykuHedefiDk, 1)),
             uykuDk.map { L("\(Bicim.sure($0))/\(uykuHedefSa) sa", "\(Bicim.sure($0))/\(uykuHedefSa) h") } ?? L("– / \(uykuHedefSa) sa", "– / \(uykuHedefSa) h")),
        ]
        return HStack(spacing: 18) {
            UcHalka(
                halkalar: satirlar.map { HalkaVeri(id: $0.0, simge: $0.1, basRenk: $0.2, sonRenk: $0.3, oran: $0.5) },
                cap: 128,
                kalinlik: 13,
                aralik: 3
            )
            VStack(alignment: .leading, spacing: 11) {
                ForEach(satirlar, id: \.0) { ad, simge, _, _, yaziRenk, _, deger in
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Image(systemName: simge).font(.system(size: 9, weight: .bold))
                            Text(ad).font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(yaziRenk)
                        Text(deger).font(.system(size: 15, weight: .heavy, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .camKart(vurgulu: false)
    }

    @ViewBuilder
    var karolar: some View {
        let liste = Duzen(karoDuzeni, tumu: Duzen.karolar).gorunen
        if !liste.isEmpty {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(liste) { karo($0.id) }
            }
        }
    }

    @ViewBuilder
    func karo(_ id: String) -> some View {
        let g = depo.bugun
        let u = depo.sonUyku
        switch id {
        case "adim":
            Karo(baslik: L("Adım", "Steps"), simge: "figure.walk", renk: SaatRenk.aktifSaat) {
                BuyukDeger(deger: Bicim.sayi(g?.adim ?? 0))
                GeometryReader { geo in
                    let oran = min(Double(g?.adim ?? 0) / Double(max(depo.adimHedefi, 1)), 1)
                    ZStack(alignment: .leading) {
                        Capsule(style: .continuous).fill(SaatRenk.aktifSaat.opacity(0.2))
                        Capsule(style: .continuous).fill(SaatRenk.aktifSaat.gradient).frame(width: max(geo.size.width * oran, 4))
                    }
                }
                .frame(height: 5)
                Text(L("hedef \(Bicim.sayi(depo.adimHedefi))", "goal \(Bicim.sayi(depo.adimHedefi))")).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        case "uyku":
            Karo(baslik: L("Uyku", "Sleep"), simge: "moon.fill", renk: Renk.uyku) {
                if let dk = u?.uykuDk {
                    BuyukDeger(deger: "\(dk / 60)", birim: L("sa \(dk % 60) dk", "h \(dk % 60) min"))
                    if let evre = u?.uykuEvre, !evre.isEmpty {
                        let sirali = Renk.evreSirasi.compactMap { k in evre[k].map { (k, $0) } }
                        let toplam = max(sirali.reduce(0) { $0 + $1.1 }, 1)
                        GeometryReader { geo in
                            HStack(spacing: 1.5) {
                                ForEach(sirali, id: \.0) { k, v in
                                    Capsule(style: .continuous).fill(Renk.evre(k)).frame(width: max(geo.size.width * CGFloat(v) / CGFloat(toplam) - 1.5, 2))
                                }
                            }
                        }
                        .frame(height: 5)
                    }
                } else {
                    BuyukDeger(deger: "--", renk: .secondary)
                    Text(L("saat bağlanınca", "when watch connects")).font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
        case "nabiz":
            Karo(baslik: L("Nabız", "Heart Rate"), simge: "heart.fill", renk: Renk.kalp) {
                if let canli {
                    NabizKaroIcerigi(canli: canli, gun: g)
                } else {
                    GunlukNabiz(gun: g)
                }
            }
        case "oksijen":
            Karo(baslik: L("Kan oksijeni", "Blood Oxygen"), simge: "drop.fill", renk: Renk.oksijen) {
                BuyukDeger(deger: g?.spo2.map { "\($0)" } ?? "--", birim: g?.spo2 == nil ? nil : "%", renk: g?.spo2 == nil ? .secondary : .primary)
                Text(g?.hrv.map { "HRV \($0) ms" } ?? L("saat bağlanınca", "when watch connects")).font(.system(size: 9)).foregroundStyle(.tertiary)
            }
        case "mesafe":
            Karo(baslik: L("Mesafe", "Distance"), simge: "location.fill", renk: Renk.adim) {
                BuyukDeger(deger: g?.mesafeKm.map { String(format: "%.2f", $0).ondalik } ?? "--", birim: "km")
                if let k = g?.kat {
                    Label(L("\(k) kat çıkıldı", "\(k) floors climbed"), systemImage: "stairs").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
        case "sicaklik":
            Karo(baslik: L("Bilek sıcaklığı", "Wrist Temperature"), simge: "thermometer.medium", renk: Renk.kalori) {
                if let seri = g?.sicaklikSeri, !seri.isEmpty {
                    BuyukDeger(deger: String(format: "%.1f", seri.last?.v ?? 0).ondalik, birim: "°C")
                    Chart {
                        ForEach(Array(seri.suffix(48).enumerated()), id: \.offset) { i, n in
                            AreaMark(x: .value("i", i), yStart: .value("alt", (seri.suffix(48).map(\.v).min() ?? 30) - 0.3), yEnd: .value("°C", n.v))
                                .foregroundStyle(LinearGradient(colors: [Renk.kalori.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom))
                                .interpolationMethod(.monotone)
                            LineMark(x: .value("i", i), y: .value("°C", n.v))
                                .foregroundStyle(Renk.kalori)
                                .interpolationMethod(.monotone)
                        }
                    }
                    .chartXAxis(.hidden).chartYAxis(.hidden)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .frame(height: 20)
                } else {
                    BuyukDeger(deger: "--", renk: .secondary)
                    Text(L("saat bağlanınca", "when watch connects")).font(.system(size: 9)).foregroundStyle(.tertiary)
                }
            }
        default: EmptyView()
        }
    }

    var hareketKarti: some View {
        let g = depo.bugun
        let adim = g?.adim ?? 0
        let oran = Double(adim) / Double(max(depo.adimHedefi, 1))
        return Kart(baslik: L("Hareket", "Move"), simge: "figure.walk", renk: Renk.adim, sag: L("hedef \(Bicim.sayi(depo.adimHedefi))", "goal \(Bicim.sayi(depo.adimHedefi))")) {
            HStack(spacing: 18) {
                ZStack {
                    Halka(oran: oran, renk: Renk.adim, kalinlik: 13)
                    VStack(spacing: 0) {
                        Text(Bicim.sayi(adim)).font(.system(size: 19, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText(value: Double(adim)))
                        Text(L("adım", "steps")).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 12) {
                    Deger(simge: "location.fill", renk: Renk.oksijen,
                          deger: g?.mesafeKm.map { String(format: "%.2f km", $0).ondalik } ?? "–", etiket: L("mesafe", "distance"))
                    Deger(simge: "flame.fill", renk: Renk.kalori, deger: g?.aktifKcal.map { "\($0) kcal" } ?? "–", etiket: L("aktif kalori", "active calories"))
                    Deger(simge: "percent", renk: Renk.adim, deger: L("%\(Int((oran * 100).rounded()))", "\(Int((oran * 100).rounded()))%"), etiket: L("hedefin", "of goal"))
                }
                Spacer(minLength: 0)
            }
            if let saatlik = g?.adimSaatlik {
                Chart {
                    ForEach(Array(saatlik.enumerated()), id: \.offset) { i, v in
                        BarMark(x: .value("Saat", i), y: .value("Adım", v), width: .fixed(9))
                            .foregroundStyle(Renk.adim.gradient)
                            .cornerRadius(2, style: .continuous)
                    }
                }
                .chartXScale(domain: -0.5...23.5)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18]) { v in
                        AxisValueLabel { Text(String(format: "%02d", v.as(Int.self) ?? 0)).font(.system(size: 9)) }
                    }
                }
                .chartYAxis(.hidden)
                .frame(height: 46)
            }
        }
    }

    var uykuKarti: some View {
        let g = depo.sonUyku
        return Kart(baslik: L("Uyku", "Sleep"), simge: "moon.zzz.fill", renk: Renk.uyku,
                    sag: g.flatMap { u in Tarih.coz(u.uykuBas).flatMap { b in Tarih.coz(u.uykuBit).map { "\(Tarih.saat.string(from: b)) → \(Tarih.saat.string(from: $0))" } } }) {
            if let g, let dk = g.uykuDk {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Bicim.sure(dk)).font(.system(size: 24, weight: .bold, design: .rounded))
                    let fark = dk - depo.uykuHedefiDk
                    Text(fark >= 0 ? L("hedefin üstünde", "above goal") : L("\(Bicim.sure(-fark)) eksik", "\(Bicim.sure(-fark)) short"))
                        .font(.system(size: 11)).foregroundStyle(fark >= 0 ? Renk.adim : .secondary)
                }
                if let evre = g.uykuEvre, !evre.isEmpty {
                    let sirali = Renk.evreSirasi.compactMap { k in evre[k].map { (k, $0) } } + evre.filter { !Renk.evreSirasi.contains($0.key) }.map { ($0.key, $0.value) }
                    let toplam = max(sirali.reduce(0) { $0 + $1.1 }, 1)
                    GeometryReader { geo in
                        HStack(spacing: 2) {
                            ForEach(sirali, id: \.0) { k, v in
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(Renk.evre(k))
                                    .frame(width: max(geo.size.width * CGFloat(v) / CGFloat(toplam) - 2, 2))
                            }
                        }
                    }
                    .frame(height: 12)
                    LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 6) {
                        ForEach(sirali, id: \.0) { k, v in
                            HStack(spacing: 6) {
                                Circle().fill(Renk.evre(k)).frame(width: 7, height: 7)
                                Text(k == "REM" ? k : k.capitalized(with: Dil.yerel)).font(.system(size: 11)).foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                Text(Bicim.sure(v)).font(.system(size: 11, weight: .medium)).monospacedDigit()
                                Text(L("%\(v * 100 / toplam)", "\(v * 100 / toplam)%")).font(.system(size: 10)).foregroundStyle(.tertiary).monospacedDigit().frame(width: 30, alignment: .trailing)
                            }
                            .padding(.trailing, 8)
                        }
                    }
                }
            } else {
                BosDurum(yazi: L("Saat bağlanınca uykun burada görünecek", "Your sleep will appear here when your watch connects"))
            }
        }
    }

    var kalpKarti: some View {
        let g = depo.bugun
        return Kart(baslik: L("Kalp", "Heart"), simge: "heart.fill", renk: Renk.kalp,
                    sag: g?.nabizOrt.map { L("ort \($0) bpm", "avg \($0) bpm") }) {
            if let seri = g?.nabizSeri, !seri.isEmpty {
                let noktalar = seri.compactMap { n in Tarih.coz(n.t).map { ($0, n.v) } }
                let taban = max((noktalar.map(\.1).min() ?? 40) - 8, 0)
                Chart {
                    ForEach(noktalar, id: \.0) { t, v in
                        AreaMark(x: .value("Zaman", t), yStart: .value("Alt", taban), yEnd: .value("Nabız", v))
                            .foregroundStyle(LinearGradient(colors: [Renk.kalp.opacity(0.35), Renk.kalp.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Zaman", t), y: .value("Nabız", v))
                            .foregroundStyle(Renk.kalp)
                            .lineStyle(StrokeStyle(lineWidth: 1.8))
                            .interpolationMethod(.monotone)
                    }
                    if let s = seciliZaman, let en = noktalar.min(by: { abs($0.0.timeIntervalSince(s)) < abs($1.0.timeIntervalSince(s)) }) {
                        RuleMark(x: .value("Seçili", en.0))
                            .foregroundStyle(.primary.opacity(0.3))
                            .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                                Text("\(en.1) bpm · \(Tarih.saat.string(from: en.0))")
                                    .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule(style: .continuous).fill(Renk.kalp.opacity(0.85)))
                                    .foregroundStyle(.white)
                            }
                        PointMark(x: .value("Seçili", en.0), y: .value("Nabız", en.1))
                            .foregroundStyle(Renk.kalp).symbolSize(40)
                    }
                    if let d = g?.dinlenme {
                        RuleMark(y: .value("Dinlenme", d))
                            .foregroundStyle(.primary.opacity(0.25))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                }
                .chartXSelection(value: $seciliZaman)
                .chartYScale(domain: taban...((noktalar.map(\.1).max() ?? 100) + 6))
                .chartXScale(domain: Calendar.current.startOfDay(for: Date())...Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date()))!)
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                        AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted))).font(.system(size: 9))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(.primary.opacity(0.07))
                        AxisValueLabel().font(.system(size: 9))
                    }
                }
                .frame(height: 92)
            } else {
                BosDurum(yazi: L("Saat bağlanınca nabzın burada görünecek", "Your heart rate will appear here when your watch connects"))
            }
            HStack {
                Deger(simge: "bed.double.fill", renk: Renk.kalp, deger: g?.dinlenme.map { "\($0)" } ?? "–", etiket: L("dinlenme", "resting"))
                Spacer()
                Deger(simge: "waveform.path.ecg", renk: Renk.uyku, deger: g?.hrv.map { "\($0) ms" } ?? "–", etiket: "HRV")
                Spacer()
                Deger(simge: "lungs.fill", renk: Renk.oksijen, deger: g?.spo2.map { L("%\($0)", "\($0)%") } ?? "–", etiket: L("oksijen", "oxygen"))
            }
        }
    }

    func antrenmanKarti(_ liste: [Antrenman]) -> some View {
        Kart(baslik: L("Antrenman", "Workout"), simge: "figure.run", renk: Renk.kalori) {
            ForEach(liste, id: \.self) { a in
                HStack {
                    Text(Antrenman.ad(a.tur)).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text([Bicim.sure(a.dk), a.km.map { String(format: "%.2f km", $0).ondalik }, a.nabiz.map { "♥ \($0)" }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
    }

    var alt: some View {
        HStack(spacing: 10) {
            if depo.demo {
                Label(L("Demo veriler", "Demo data"), systemImage: "sparkles").foregroundStyle(.orange)
            } else if let hata = depo.hata {
                Label(hata, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            } else if let s = depo.sonCekim {
                Text(L("Güncellendi \(Tarih.saat.string(from: s))", "Updated \(Tarih.saat.string(from: s))")).foregroundStyle(.tertiary)
            }
            Spacer()
            if !onizleme { GuncellemeDugmesi() }
            if !duzenleniyor { Button(L("Düzenle", "Edit")) { withAnimation(.smooth) { duzenleniyor = true } }.buttonStyle(.plain).foregroundStyle(.secondary) }
            if Ayar.simdi.notesFolder != nil { Button(L("Notu aç", "Open note")) { depo.notuAc() }.buttonStyle(.plain).foregroundStyle(.secondary) }
            Menu {
                Stepper(L("Adım hedefi: \(Bicim.sayi(depo.adimHedefi))", "Step goal: \(Bicim.sayi(depo.adimHedefi))"), value: $depo.adimHedefi, in: 2000...30000, step: 1000)
                Stepper(L("Kalori hedefi: \(depo.kaloriHedefi) kcal", "Calorie goal: \(depo.kaloriHedefi) kcal"), value: $depo.kaloriHedefi, in: 100...1500, step: 50)
                Stepper(L("Antrenman hedefi: \(depo.antrenmanHedefiDk) dk", "Workout goal: \(depo.antrenmanHedefiDk) min"), value: $depo.antrenmanHedefiDk, in: 5...180, step: 5)
                Stepper(L("Aktif saat hedefi: \(depo.aktifSaatHedefi)", "Active hours goal: \(depo.aktifSaatHedefi)"), value: $depo.aktifSaatHedefi, in: 4...16)
                Stepper(L("Uyku hedefi: \(Bicim.sure(depo.uykuHedefiDk))", "Sleep goal: \(Bicim.sure(depo.uykuHedefiDk))"), value: $depo.uykuHedefiDk, in: 300...600, step: 30)
                Divider()
                Toggle(L("Şeffaf Liquid Glass", "Clear Liquid Glass"), isOn: $camSeffaf)
                Toggle(L("Demo veriler", "Demo data"), isOn: $depo.demo)
                Picker("Language / Dil", selection: $dil) {
                    Text("English").tag("en")
                    Text("Türkçe").tag("tr")
                }
                if let canli {
                    CanliNabizAyarlari(canli: canli)
                }
                Divider()
                GuncellemeMenusu()
                Divider()
                Button(L("Çıkış", "Quit")) { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "gearshape.fill")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .font(.system(size: 11))
    }
}

struct TrendKarti: View {
    @ObservedObject var depo: SaglikDeposu
    @State private var sekme = 0
    @State var seciliGun: String?
    @State var seciliEvre: String?

    static func evreAdi(_ k: String) -> String {
        switch k {
        case "derin": return L("Derin uyku", "Deep sleep")
        case "hafif": return L("Hafif uyku", "Light sleep")
        case "REM": return L("REM uykusu", "REM sleep")
        case "uyku": return L("Uyku", "Sleep")
        default: return k.prefix(1).uppercased(with: Dil.yerel) + k.dropFirst()
        }
    }

    /// Stage at height 'saat' from the bottom of the bar; nil if above the bar.
    static func evreBul(_ evre: [String: Int], saat: Double) -> String? {
        var ust = 0.0
        guard saat >= 0 else { return nil }
        for k in Renk.evreSirasi {
            guard let dk = evre[k] else { continue }
            ust += Double(dk) / 60
            if saat <= ust { return k }
        }
        return nil
    }

    /// Selects the night and stage under the pointer; clears the selection outside the plot area.
    func isaretle(_ p: CGPoint, _ grafik: ChartProxy, _ geo: GeometryProxy) {
        guard let cerceve = grafik.plotFrame.map({ geo[$0] }), cerceve.contains(p),
              let gun = grafik.value(atX: p.x - cerceve.minX, as: String.self) else {
            seciliGun = nil
            seciliEvre = nil
            return
        }
        let saat = grafik.value(atY: p.y - cerceve.minY, as: Double.self) ?? -1
        seciliGun = gun
        seciliEvre = depo.son7.first { $0.gun == gun }?.uykuEvre.flatMap { Self.evreBul($0, saat: saat) }
    }

    func evreParlakligi(_ gun: String, _ evre: String) -> Double {
        guard let s = seciliGun else { return 1 }
        guard s == gun else { return seciliEvre == nil ? 0.3 : 0.18 }
        return seciliEvre == nil || seciliEvre == evre ? 1 : 0.3
    }

    var body: some View {
        let renk = sekme == 0 ? Renk.uyku : sekme == 1 ? Renk.adim : Renk.kalp
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(Array([L("Uyku", "Sleep"), L("Adım", "Steps"), L("Nabız", "Heart Rate")].enumerated()), id: \.offset) { i, ad in
                    let secili = sekme == i
                    Text(ad)
                        .font(.system(size: 12, weight: secili ? .semibold : .medium))
                        .foregroundStyle(secili ? Color.white : Color.secondary)
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background {
                            if secili {
                                Capsule(style: .continuous).fill(renk.gradient).matchedGeometryEffect(id: "sekme", in: sekmeAlani)
                            }
                        }
                        .contentShape(Capsule(style: .continuous))
                        .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { sekme = i; seciliGun = nil; seciliEvre = nil } }
                }
                Spacer()
                Text(sekme == 2 ? L("30 gün", "30 days") : L("7 gün", "7 days")).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            trendBasligi(renk: renk)
            Group {
                switch sekme {
                case 0: uykuTrend
                case 1: adimTrend
                default: nabizTrend
                }
            }
            .frame(height: 118)
            .id(sekme)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .camKart(vurgulu: false)
    }

    @Namespace private var sekmeAlani

    @ViewBuilder
    func trendBasligi(renk: Color) -> some View {
        let secili = seciliGun.flatMap { s in depo.son30.first { $0.gun == s } }
        let (deger, alt): (String, String) = {
            switch sekme {
            case 0:
                if let g = secili, let k = seciliEvre, let dk = g.uykuEvre?[k] {
                    let toplam = max(g.uykuEvre?.values.reduce(0, +) ?? 0, 1)
                    return ("\(Self.evreAdi(k)) \(Bicim.sure(dk))", L("\(Tarih.uzunGun.string(from: g.tarih)) · %\(dk * 100 / toplam)", "\(Tarih.uzunGun.string(from: g.tarih)) · \(dk * 100 / toplam)%"))
                }
                if let g = secili { return (g.uykuDk.map(Bicim.sure) ?? L("veri yok", "no data"), Tarih.uzunGun.string(from: g.tarih)) }
                let u = depo.son7.compactMap(\.uykuDk)
                return (u.isEmpty ? "–" : Bicim.sure(u.reduce(0, +) / u.count), L("gecelik ortalama uyku", "avg sleep per night"))
            case 1:
                if let g = secili { return (Bicim.sayi(g.adim ?? 0), Tarih.uzunGun.string(from: g.tarih)) }
                let a = depo.son7.compactMap(\.adim)
                return (a.isEmpty ? "–" : Bicim.sayi(a.reduce(0, +) / a.count), L("günlük ortalama adım", "avg steps per day"))
            default:
                if let g = secili { return (g.dinlenme.map { "\($0) bpm" } ?? L("veri yok", "no data"), Tarih.uzunGun.string(from: g.tarih)) }
                let d = depo.son30.compactMap(\.dinlenme)
                return (d.isEmpty ? "–" : "\(d.reduce(0, +) / d.count) bpm", L("ortalama dinlenme nabzı", "avg resting heart rate"))
            }
        }()
        VStack(alignment: .leading, spacing: 1) {
            Text(deger)
                .font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(secili == nil ? Color.primary : seciliEvre.map { $0 == "derin" ? Renk.uyku : Renk.evre($0) } ?? renk)
            Text(alt).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    func gunEkseni() -> some AxisContent {
        AxisMarks { v in
            AxisValueLabel {
                if let s = v.as(String.self), let d = Tarih.gun.date(from: s) {
                    let bugun = s == depo.bugun?.gun
                    Text(bugun ? L("Bugün", "Today") : Tarih.kisaGun.string(from: d))
                        .font(.system(size: 9, weight: bugun ? .bold : .regular))
                        .foregroundStyle(bugun ? Color.primary : Color.secondary)
                }
            }
        }
    }

    func cubukStili(_ g: Gun, renk: Color, veri: Bool) -> AnyShapeStyle {
        if !veri { return AnyShapeStyle(Color.primary.opacity(0.08)) }
        if let s = seciliGun { return s == g.gun ? AnyShapeStyle(renk.gradient) : AnyShapeStyle(renk.opacity(0.28)) }
        return g.gun == depo.bugun?.gun ? AnyShapeStyle(renk.gradient) : AnyShapeStyle(renk.opacity(0.55))
    }

    var adimTrend: some View {
        let gunler = depo.son7
        let tepe = Double(max(depo.adimHedefi, gunler.compactMap(\.adim).max() ?? 0)) * 1.15
        return Chart {
            ForEach(gunler) { g in
                let v = Double(g.adim ?? 0)
                BarMark(x: .value("Gün", g.gun), y: .value("Adım", v > 0 ? v : tepe * 0.03), width: .ratio(0.5))
                    .foregroundStyle(cubukStili(g, renk: Renk.adim, veri: v > 0))
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 7, style: .continuous))
            }
            RuleMark(y: .value("Hedef", depo.adimHedefi))
                .foregroundStyle(Renk.adim.opacity(0.45))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text(L("hedef", "goal")).font(.system(size: 8, weight: .medium)).foregroundStyle(Renk.adim.opacity(0.8))
                }
        }
        .chartYScale(domain: 0...tepe)
        .chartXAxis { gunEkseni() }
        .chartYAxis(.hidden)
        .chartXSelection(value: $seciliGun)
    }

    var uykuTrend: some View {
        let gunler = depo.son7
        let tepe = max(Double(depo.uykuHedefiDk), Double(gunler.compactMap(\.uykuDk).max() ?? 0)) / 60 * 1.15
        return Chart {
            ForEach(gunler) { g in
                if let evre = g.uykuEvre, !evre.isEmpty {
                    ForEach(Renk.evreSirasi.filter { evre[$0] != nil }, id: \.self) { k in
                        BarMark(x: .value("Gün", g.gun), y: .value("Saat", Double(evre[k] ?? 0) / 60), width: .ratio(0.5))
                            .foregroundStyle(Renk.evre(k).opacity(evreParlakligi(g.gun, k)))
                            .shadow(color: seciliGun == g.gun && seciliEvre == k ? Renk.evre(k).opacity(0.9) : .clear, radius: 6)
                    }
                } else {
                    let v = Double(g.uykuDk ?? 0) / 60
                    BarMark(x: .value("Gün", g.gun), y: .value("Saat", v > 0 ? v : tepe * 0.03), width: .ratio(0.5))
                        .foregroundStyle(cubukStili(g, renk: Renk.uyku, veri: v > 0))
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 7, style: .continuous))
                }
            }
            RuleMark(y: .value("Hedef", Double(depo.uykuHedefiDk) / 60))
                .foregroundStyle(Renk.uyku.opacity(0.5))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
                .annotation(position: .top, alignment: .trailing, spacing: 2) {
                    Text(L("hedef", "goal")).font(.system(size: 8, weight: .medium)).foregroundStyle(Renk.uyku.opacity(0.9))
                }
        }
        .chartYScale(domain: 0...tepe)
        .chartXAxis { gunEkseni() }
        .chartYAxis(.hidden)
        .chartOverlay { grafik in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { durum in
                        if case .active(let p) = durum { isaretle(p, grafik, geo) } else { seciliGun = nil; seciliEvre = nil }
                    }
            }
        }
    }

    var nabizTrend: some View {
        let noktalar = depo.son30.compactMap { g in g.dinlenme.map { (g.gun, g.tarih, $0) } }
        return Group {
            if noktalar.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "heart.text.square").font(.system(size: 22)).foregroundStyle(Renk.kalp.opacity(0.5))
                    Text(L("Saat bağlanınca 30 günlük dinlenme nabzın burada görünecek", "Your 30-day resting heart rate will appear here when your watch connects"))
                        .font(.system(size: 11)).foregroundStyle(.tertiary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let alt = (noktalar.map(\.2).min() ?? 50) - 4, ust = (noktalar.map(\.2).max() ?? 70) + 4
                Chart {
                    ForEach(noktalar, id: \.0) { _, t, v in
                        AreaMark(x: .value("Gün", t), yStart: .value("Alt", alt), yEnd: .value("bpm", v))
                            .foregroundStyle(LinearGradient(colors: [Renk.kalp.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom))
                            .interpolationMethod(.monotone)
                        LineMark(x: .value("Gün", t), y: .value("bpm", v))
                            .foregroundStyle(Renk.kalp)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                    if let s = seciliGun, let n = noktalar.first(where: { $0.0 == s }) {
                        RuleMark(x: .value("Seçili", n.1)).foregroundStyle(.primary.opacity(0.2))
                        PointMark(x: .value("Gün", n.1), y: .value("bpm", n.2))
                            .foregroundStyle(Renk.kalp).symbolSize(60)
                    }
                }
                .chartYScale(domain: alt...ust)
                .chartXSelection(value: Binding(
                    get: { seciliGun.flatMap { Tarih.gun.date(from: $0) } },
                    set: { d in seciliGun = d.map { Tarih.gun.string(from: $0) } }))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisValueLabel(format: .dateTime.day().month(.abbreviated)).font(.system(size: 9))
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in
                        AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                        AxisValueLabel().font(.system(size: 9))
                    }
                }
            }
        }
    }
}

struct CanliNabizDegeri: View {
    @ObservedObject var canli: CanliNabiz
    @State private var atis = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            BuyukDeger(deger: "\(canli.bpm ?? 0)", birim: "bpm", renk: canli.yuksek ? Renk.kalp : .primary)
            HStack(spacing: 4) {
                Circle().fill(Renk.kalp).frame(width: 6, height: 6)
                    .scaleEffect(atis ? 1.4 : 0.8).opacity(atis ? 1 : 0.5)
                Text(L("CANLI", "LIVE")).font(.system(size: 9, weight: .heavy)).foregroundStyle(Renk.kalp)
            }
            .onAppear {
                withAnimation(.easeInOut(duration: 60.0 / Double(max(canli.bpm ?? 60, 30))).repeatForever(autoreverses: true)) { atis = true }
            }
        }
    }
}

struct CanliNabizAyarlari: View {
    @ObservedObject var canli: CanliNabiz

    var body: some View {
        Toggle(L("Canlı nabız (Bluetooth)", "Live heart rate (Bluetooth)"), isOn: $canli.acik)
        Toggle(L("Canlı nabız demosu", "Live heart rate demo"), isOn: $canli.demo)
        if canli.hatirlaniyor { Button(L("Saati unut, yenisini ara", "Forget this watch, look for another")) { canli.unut() } }
        Stepper(L("Kalp simgesi eşiği: \(canli.esik) bpm", "Heart icon threshold: \(canli.esik) bpm"), value: $canli.esik, in: 70...180, step: 5)
        Text(L("Durum: \(canli.durum)\(canli.cihazAdi.map { " · \($0)" } ?? "")", "Status: \(canli.durum)\(canli.cihazAdi.map { " · \($0)" } ?? "")"))
    }
}

// Shows live heart rate when available, otherwise today's heart rate curve (including on disconnect); observes `canli` so it switches instantly.
struct NabizKaroIcerigi: View {
    @ObservedObject var canli: CanliNabiz
    let gun: Gun?

    var body: some View {
        if canli.bpm != nil {
            CanliNabizDegeri(canli: canli)
        } else {
            GunlukNabiz(gun: gun)
        }
    }
}

struct GunlukNabiz: View {
    let gun: Gun?

    var body: some View {
        if let seri = gun?.nabizSeri, !seri.isEmpty {
            BuyukDeger(deger: "\(seri.last?.v ?? 0)", birim: "bpm")
            Chart {
                ForEach(Array(seri.suffix(32).enumerated()), id: \.offset) { i, n in
                    LineMark(x: .value("i", i), y: .value("bpm", n.v))
                        .foregroundStyle(Renk.kalp)
                        .interpolationMethod(.monotone)
                }
            }
            .chartXAxis(.hidden).chartYAxis(.hidden)
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 20)
        } else {
            BuyukDeger(deger: "--", renk: .secondary)
            Text(gun?.dinlenme.map { L("dinlenme \($0)", "resting \($0)") } ?? L("saat bağlanınca", "when watch connects")).font(.system(size: 9)).foregroundStyle(.tertiary)
        }
    }
}
