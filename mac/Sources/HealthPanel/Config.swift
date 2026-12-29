import Foundation

// Personal settings live in ~/.config/health-panel/config.json, never in the code (see config.example.json).
struct Ayar: Codable {
    var server: String?
    var key: String?
    var notesFolder: String?
    var age: Int?
    var city: String?
    var latitude: Double?
    var longitude: Double?

    static let yol = "~/.config/health-panel/config.json"
    static let simdi: Ayar = {
        let dosya = URL(fileURLWithPath: NSString(string: yol).expandingTildeInPath)
        guard let data = try? Data(contentsOf: dosya), let a = try? JSONDecoder().decode(Ayar.self, from: data) else { return Ayar() }
        return a
    }()

    /// server: "https://your-domain/health"
    func istek(_ ek: String) -> URLRequest? {
        guard let server, let key, !key.isEmpty, let url = URL(string: server + ek), url.host != nil else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        return r
    }
}
