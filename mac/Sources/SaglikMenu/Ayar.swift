import Foundation

// Kişisel ayarlar koda değil ~/.config/saglik-paneli/ayar.json dosyasına yazılır (örnek: ayar.ornek.json).
struct Ayar: Codable {
    var sunucu: String?
    var anahtar: String?
    var notKlasoru: String?
    var yas: Int?
    var sehir: String?
    var enlem: Double?
    var boylam: Double?

    static let yol = "~/.config/saglik-paneli/ayar.json"
    static let simdi: Ayar = {
        let dosya = URL(fileURLWithPath: NSString(string: yol).expandingTildeInPath)
        guard let data = try? Data(contentsOf: dosya), let a = try? JSONDecoder().decode(Ayar.self, from: data) else { return Ayar() }
        return a
    }()

    /// sunucu: "https://alan-adin/saglik"
    func istek(_ ek: String) -> URLRequest? {
        guard let sunucu, let anahtar, !anahtar.isEmpty, let url = URL(string: sunucu + ek), url.host != nil else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(anahtar, forHTTPHeaderField: "x-api-key")
        return r
    }
}
