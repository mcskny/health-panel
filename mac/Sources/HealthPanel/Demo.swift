import Foundation

enum Demo {
    // Makes 30 days of realistic fake data up to today; the same day always gives the same result.
    static func ozet() -> Ozet {
        var rng = Tohum(Int(Date().timeIntervalSince1970 / 86400))
        let tz = TimeZone(identifier: "Europe/Istanbul")!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let simdi = Date()
        let bugun = cal.startOfDay(for: simdi)
        let saatSimdi = cal.component(.hour, from: simdi)
        let iso = ISO8601DateFormatter()
        iso.timeZone = tz
        var gunler: [Gun] = []

        for geri in stride(from: 29, through: 0, by: -1) {
            let gunBas = cal.date(byAdding: .day, value: -geri, to: bugun)!
            let sonSaat = geri == 0 ? saatSimdi : 23
            var saatlik = [Int](repeating: 0, count: 24)
            for h in 0...sonSaat {
                saatlik[h] = (8...22).contains(h) ? rng.int(150, 1300) : rng.int(0, 60)
            }
            let antrenmanVar = geri == 0 || rng.int(0, 2) > 0
            let antSaat = geri == 0 ? min(8, sonSaat) : 18
            if antrenmanVar && sonSaat >= antSaat { saatlik[antSaat] += 3800 }
            let adim = saatlik.reduce(0, +)

            var nabiz: [NabizNokta] = []
            var t = gunBas
            while t <= (geri == 0 ? simdi : cal.date(byAdding: .day, value: 1, to: gunBas)!) {
                let h = cal.component(.hour, from: t)
                var v = h < 7 ? 54 + rng.int(0, 8) : 68 + rng.int(-4, 16)
                if antrenmanVar && h == antSaat { v += 55 }
                nabiz.append(NabizNokta(t: iso.string(from: t), v: v))
                t = t.addingTimeInterval(900)
            }

            let uyku = rng.int(330, 500)
            let bit = cal.date(byAdding: .minute, value: 7 * 60 + rng.int(0, 70), to: gunBas)!
            let derin = uyku * rng.int(15, 24) / 100
            let rem = uyku * rng.int(18, 25) / 100
            let uyanik = rng.int(5, 30)
            let hafif = uyku - derin - rem - uyanik

            gunler.append(Gun(
                gun: Tarih.gun.string(from: gunBas),
                adim: adim,
                adimSaatlik: saatlik,
                mesafeKm: Double(adim) * 0.00072,
                aktifKcal: adim / 22 + (antrenmanVar ? 180 : 0),
                toplamKcal: 1700 + adim / 20,
                uykuDk: uyku,
                uykuBas: iso.string(from: bit.addingTimeInterval(TimeInterval(-uyku * 60))),
                uykuBit: iso.string(from: bit),
                uykuEvre: ["derin": derin, "hafif": hafif, "REM": rem, "uyanık": uyanik],
                nabizOrt: nabiz.map(\.v).reduce(0, +) / max(nabiz.count, 1),
                nabizMin: nabiz.map(\.v).min(),
                nabizMax: nabiz.map(\.v).max(),
                nabizSeri: nabiz,
                dinlenme: 55 + rng.int(0, 6),
                hrv: 38 + rng.int(0, 22),
                spo2: 96 + rng.int(0, 3),
                antrenman: antrenmanVar && sonSaat >= antSaat
                    ? [Antrenman(tur: "running", bas: iso.string(from: cal.date(byAdding: .hour, value: antSaat, to: gunBas)!),
                                 dk: 32 + rng.int(0, 15), km: 4.2 + Double(rng.int(0, 15)) / 10, nabiz: 148 + rng.int(0, 12))]
                    : nil,
                kilo: nil,
                hazirlik: Hazirlik(puan: 62 + rng.int(0, 30), durum: "İyi",
                                   bilesen: ["hrv": 55 + rng.int(0, 40), "dinlenme": 50 + rng.int(0, 45), "uyku": min(uyku * 100 / 480, 100),
                                             "kalite": 60 + rng.int(0, 40), "yuk": 35 + rng.int(0, 60), "sicaklik": 45 + rng.int(0, 25)], kalibreGun: 14,
                                   ogrenme: Ogrenme(geriGun: 12, gerekGun: 8, etkin: true)),
                skor: Skor(uyku: min(uyku * 100 / 500, 100), ihtiyacDk: 500, yuk: Double(rng.int(50, 150)) / 10, borcDk: rng.int(0, 400)),
                kat: 4 + rng.int(0, 14),
                sicaklik: 33.1, sicaklikMin: 31.8, sicaklikMax: 34.2,
                sicaklikSeri: nabiz.enumerated().map { i, n in
                    SicaklikNokta(t: n.t, v: 32.6 + sin(Double(i) / 9) * 0.6 + Double(rng.int(-10, 10)) / 100)
                }))
        }
        return Ozet(olusturma: iso.string(from: simdi), kayitVar: true, gunler: gunler)
    }
}

struct Tohum {
    private var durum: UInt64
    init(_ t: Int) { durum = UInt64(truncatingIfNeeded: t) &* 0x9E3779B97F4A7C15 | 1 }
    mutating func int(_ a: Int, _ b: Int) -> Int {
        durum ^= durum << 13; durum ^= durum >> 7; durum ^= durum << 17
        return a + Int(durum % UInt64(b - a + 1))
    }
}
