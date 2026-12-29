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
        guard let server, let key, !key.isEmpty, let url = URL(string: server + ek), let host = url.host,
              url.scheme?.lowercased() == "https" || ["localhost", "127.0.0.1"].contains(host) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 20)
        r.setValue(key, forHTTPHeaderField: "x-api-key")
        return r
    }

    /// Requests that carry the key. Redirects are not followed, so the key never goes to another address.
    static let oturum = URLSession(configuration: .ephemeral, delegate: YonlendirmeYok(), delegateQueue: nil)
}

private final class YonlendirmeYok: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
