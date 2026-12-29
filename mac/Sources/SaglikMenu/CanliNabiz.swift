import CoreBluetooth
import Foundation
import SwiftUI

// Saatin "Nabız verisi yayını" (HR Data Broadcasts) açıkken standart Bluetooth
// nabız servisine (0x180D) bağlanır ve nabzı saniyesi saniyesine okur.
@MainActor
final class CanliNabiz: NSObject, ObservableObject {
    static let shared = CanliNabiz()
    @Published var bpm: Int?
    @Published var durum = "Kapalı" {
        didSet { if durum != oldValue { kaydet("durum: \(durum)") } }
    }

    private let kayitYolu: URL = {
        let k = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("SaglikMenu")
        try? FileManager.default.createDirectory(at: k, withIntermediateDirectories: true)
        return k.appendingPathComponent("canli.log")
    }()

    func kaydet(_ satir: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let yazi = "\(f.string(from: Date())) \(satir)\n"
        if let h = try? FileHandle(forWritingTo: kayitYolu) {
            h.seekToEndOfFile()
            h.write(yazi.data(using: .utf8)!)
            try? h.close()
        } else {
            try? yazi.write(to: kayitYolu, atomically: true, encoding: .utf8)
        }
    }
    @Published var bagli = false
    @Published var cihazAdi: String?
    @AppStorage("canliNabizAcik") var acik = true {
        didSet { acik ? baslat() : durdur() }
    }
    @AppStorage("nabizEsigi") var esik = 100
    @AppStorage("canliDemo") var demo = false {
        didSet { demo ? demoBaslat() : demoDurdur() }
    }
    @Published var faz: Double = 0
    private var esikUstuBas: Date?
    var esikUstuSure: TimeInterval { esikUstuBas.map { Date().timeIntervalSince($0) } ?? 0 }

    struct Okuma {
        let tarih: Date
        let bpm: Int
    }

    // Son 15 dakikanın okumaları: toparlanma ve ani yükselme hesapları buna dayanır.
    private(set) var gecmisOkuma: [Okuma] = []

    private func esikTakip() {
        let simdi = Date()
        if let b = bpm {
            gecmisOkuma.append(Okuma(tarih: simdi, bpm: b))
            gecmisOkuma.removeAll { simdi.timeIntervalSince($0.tarih) > 900 }
        }
        if let b = bpm, b >= esik {
            if esikUstuBas == nil { esikUstuBas = simdi }
        } else {
            esikUstuBas = nil
        }
    }

    // Son 3 dakikanın en yüksek okuması (eşitlikte en yenisi): egzersizin bittiği an.
    var tepe: Okuma? {
        let simdi = Date()
        return gecmisOkuma
            .filter { simdi.timeIntervalSince($0.tarih) <= 180 }
            .reduce(nil) { (en: Okuma?, o: Okuma) in
                guard let en else { return o }
                return o.bpm >= en.bpm ? o : en
            }
    }

    // Verilen ana en yakın okuma (10 saniye içinde).
    func deger(at hedef: Date) -> Int? {
        guard let o = gecmisOkuma.min(by: { abs($0.tarih.timeIntervalSince(hedef)) < abs($1.tarih.timeIntervalSince(hedef)) }),
              abs(o.tarih.timeIntervalSince(hedef)) <= 10 else { return nil }
        return o.bpm
    }

    // Son 2 dakikadaki en düşük değere göre şu anki artış.
    var son2DakikaArtis: Int? {
        let simdi = Date()
        let pencere = gecmisOkuma.filter { simdi.timeIntervalSince($0.tarih) <= 120 }
        guard let ilk = pencere.first, simdi.timeIntervalSince(ilk.tarih) >= 60,
              let enDusuk = pencere.map(\.bpm).min(), let b = bpm else { return nil }
        return b - enDusuk
    }
    private var evre: Double = 0
    private var atisZamanlayici: Timer?
    private var demoZamanlayici: Timer?
    @AppStorage("nabizCihazi") private var hatirlananCihaz = ""

    private var merkez: CBCentralManager?
    private var cevre: CBPeripheral?
    private var sonOkuma = Date.distantPast
    private var bayatZamanlayici: Timer?

    private let nabizServisi = CBUUID(string: "180D")
    private let nabizOlcumu = CBUUID(string: "2A37")

    var yuksek: Bool {
        guard let bpm else { return false }
        return bpm >= esik
    }

    override init() {
        super.init()
        if acik { baslat() }
        if demo { demoBaslat() }
        atisKur()
        bayatZamanlayici = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.bpm != nil, Date().timeIntervalSince(self.sonOkuma) > 15 { self.bpm = nil }
            }
        }
    }

    func baslat() {
        if merkez == nil {
            merkez = CBCentralManager(delegate: self, queue: nil)
        } else if merkez?.state == .poweredOn {
            tara()
        }
    }

    func durdur() {
        merkez?.stopScan()
        if let cevre { merkez?.cancelPeripheralConnection(cevre) }
        cevre = nil
        bpm = nil
        bagli = false
        durum = "Kapalı"
    }

    private func tara() {
        guard acik, let merkez, merkez.state == .poweredOn else { return }
        if let bagliOlan = merkez.retrieveConnectedPeripherals(withServices: [nabizServisi]).first {
            baglan(bagliOlan)
            return
        }
        durum = "Saat aranıyor…"
        merkez.scanForPeripherals(withServices: [nabizServisi], options: nil)
    }

    private func baglan(_ p: CBPeripheral) {
        merkez?.stopScan()
        cevre = p
        p.delegate = self
        cihazAdi = p.name
        durum = "Bağlanıyor…"
        merkez?.connect(p, options: nil)
    }

    // Kalp atışı: her vuruşta hızla kırmızıya çıkar, yavaşça beyaza söner (30 kare/sn).
    private func atisKur() {
        atisZamanlayici?.invalidate()
        atisZamanlayici = Timer.scheduledTimer(withTimeInterval: 1.0 / 20, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.yuksek, let bpm = self.bpm else {
                    if self.faz != 0 { self.faz = 0 }
                    return
                }
                self.evre = (self.evre + Double(bpm) / 60.0 / 20.0).truncatingRemainder(dividingBy: 1)
                let x = self.evre
                let ham = x < 0.12 ? x / 0.12 : exp(-(x - 0.12) * 4.5)
                let yeni = (ham * 8).rounded() / 8
                if yeni != self.faz { self.faz = yeni }
            }
        }
    }

    func demoBaslat() {
        demoZamanlayici?.invalidate()
        var deger = 112.0
        demoZamanlayici = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                deger = min(max(deger + Double.random(in: -4...5), 96), 142)
                self.bpm = Int(deger)
                self.sonOkuma = Date()
                self.esikTakip()
                self.durum = "Demo"
            }
        }
    }

    func demoDurdur() {
        demoZamanlayici?.invalidate()
        demoZamanlayici = nil
        bpm = nil
        durum = bagli ? "Bağlandı" : "Kapalı"
    }

    fileprivate func olcumuCoz(_ veri: Data) {
        guard veri.count >= 2 else { return }
        let bayrak = veri[0]
        let deger = (bayrak & 0x01) == 0 ? Int(veri[1]) : (veri.count >= 3 ? Int(veri[1]) | (Int(veri[2]) << 8) : 0)
        guard deger > 20, deger < 250 else { return }
        if bpm == nil { kaydet("ilk nabız: \(deger) bpm") }
        if bpm != deger { bpm = deger }
        sonOkuma = Date()
        esikTakip()
    }
}

extension CanliNabiz: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let s = central.state
        Task { @MainActor in
            switch s {
            case .poweredOn: self.tara()
            case .unauthorized: self.durum = "Bluetooth izni yok"
            case .poweredOff: self.durum = "Bluetooth kapalı"
            default: self.durum = "Bluetooth hazır değil"
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        Task { @MainActor in
            self.kaydet("bulundu: \(peripheral.name ?? "adsız") \(peripheral.identifier.uuidString.prefix(8)) rssi \(RSSI)")
            let id = peripheral.identifier.uuidString
            if self.hatirlananCihaz.isEmpty || self.hatirlananCihaz == id || (peripheral.name ?? "").localizedCaseInsensitiveContains("HUAWEI") {
                self.baglan(peripheral)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            self.hatirlananCihaz = peripheral.identifier.uuidString
            self.durum = "Bağlandı"
            self.bagli = true
            peripheral.discoverServices([self.nabizServisi])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.bagli = false
            self.bpm = nil
            self.durum = "Bağlantı koptu, yeniden aranıyor…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.tara() }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            self.durum = "Bağlanamadı, yeniden aranıyor…"
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.tara() }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let uuid = CBUUID(string: "2A37")
        for s in peripheral.services ?? [] where s.uuid == CBUUID(string: "180D") {
            peripheral.discoverCharacteristics([uuid], for: s)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.uuid == CBUUID(string: "2A37") {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let veri = characteristic.value else { return }
        Task { @MainActor in self.olcumuCoz(veri) }
    }
}
