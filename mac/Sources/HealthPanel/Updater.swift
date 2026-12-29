import AppKit
import SwiftUI

// Looks for new versions with update.sh in the folder the app was installed from, and runs it when asked.
// Nothing is installed without a click.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Durum: Equatable { case bos, bakiliyor, guncel, var_(Int), kuruluyor, hata }

    @Published private(set) var durum = Durum.bos
    @AppStorage("updateCheck") var otomatik = true

    static let surum = Bundle.main.object(forInfoDictionaryKey: "HealthPanelCommit") as? String
    static let gunluk = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/HealthPanel-update.log")
    private let betik: String? = {
        guard let repo = Bundle.main.object(forInfoDictionaryKey: "HealthPanelRepo") as? String else { return nil }
        let y = repo + "/update.sh"
        return FileManager.default.isExecutableFile(atPath: y) ? y : nil
    }()
    private var zamanlayici: Timer?

    var kullanilir: Bool { betik != nil }

    private init() {
        guard betik != nil else { return }
        zamanlayici = Timer.scheduledTimer(withTimeInterval: 86400, repeats: true) { [weak self] _ in
            Task { @MainActor in if self?.otomatik == true { self?.bak() } }
        }
        if otomatik { bak() }
    }

    func bak() {
        guard let betik, durum != .bakiliyor, durum != .kuruluyor else { return }
        durum = .bakiliyor
        let p = Process(), boru = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [betik, "--check"]
        p.standardOutput = boru
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in
            let cikti = String(decoding: boru.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let sayi = p.terminationStatus == 0 ? Int(cikti.trimmingCharacters(in: .whitespacesAndNewlines)) : nil
            Task { @MainActor in self.durum = sayi.map { $0 > 0 ? .var_($0) : .guncel } ?? .hata }
        }
        do { try p.run() } catch { durum = .hata }
    }

    /// The installer quits and reopens the app, so the script runs in its own process group.
    func kur() {
        guard let betik, durum != .kuruluyor else { return }
        durum = .kuruluyor
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", "setopt monitor; /bin/bash \"$0\" > \"$1\" 2>&1 & wait $!", betik, Self.gunluk.path]
        p.terminationHandler = { p in
            let tamam = p.terminationStatus == 0
            Task { @MainActor in self.durum = tamam ? .guncel : .hata }
        }
        do { try p.run() } catch { durum = .hata }
    }
}

struct GuncellemeDugmesi: View {
    @ObservedObject var g = Updater.shared

    var body: some View {
        if case .var_ = g.durum {
            Button { g.kur() } label: {
                Label(L("Güncelle", "Update"), systemImage: "arrow.down.circle.fill").foregroundStyle(Renk.adim)
            }
            .buttonStyle(.plain)
        } else if g.durum == .kuruluyor {
            Text(L("Güncelleniyor…", "Updating…")).foregroundStyle(.secondary)
        }
    }
}

struct GuncellemeMenusu: View {
    @ObservedObject var g = Updater.shared

    var body: some View {
        if g.kullanilir {
            switch g.durum {
            case .var_(let n):
                Button(L("Güncelle (\(n) yenilik)", "Update now (\(n) new)")) { g.kur() }
            case .kuruluyor:
                Text(L("Güncelleniyor…", "Updating…"))
            default:
                Button(g.durum == .bakiliyor ? L("Bakılıyor…", "Checking…") : L("Güncelleme denetle", "Check for updates")) { g.bak() }
                    .disabled(g.durum == .bakiliyor)
                if g.durum == .guncel { Text(L("Uygulama güncel", "Up to date")) }
                if g.durum == .hata {
                    Button(L("Güncelleme olmadı: günlüğü aç", "Update failed: open the log")) { NSWorkspace.shared.open(Updater.gunluk) }
                }
            }
            Toggle(L("Her gün güncelleme denetle", "Check for updates daily"), isOn: g.$otomatik)
            if let s = Updater.surum { Text(L("Sürüm: \(s)", "Version: \(s)")) }
        }
    }
}
