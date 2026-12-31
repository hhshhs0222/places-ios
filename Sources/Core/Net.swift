import Foundation
import CryptoKit

struct DownloadItem {
    var url: String
    var path: String
    var sha1: String = ""
    var size: Int = 0
}

enum Net {
    static func request(_ url: String, method: String = "GET",
                        body: Data? = nil, headers: [String: String] = [:]) async -> (Data?, Int) {
        guard let u = URL(string: url) else { return (nil, 0) }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.httpBody = body
        req.timeoutInterval = 120
        req.setValue("places-launcher/1.0", forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return await withCheckedContinuation { cont in
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                cont.resume(returning: (data, code))
            }.resume()
        }
    }

    static func get(_ url: String) async -> Data? {
        let (d, c) = await request(url)
        return (200..<300).contains(c) ? d : nil
    }

    static func postJSON(_ url: String, _ obj: [String: Any]) async -> Data? {
        let body = try? JSONSerialization.data(withJSONObject: obj)
        let (d, c) = await request(url, method: "POST", body: body,
                                   headers: ["Content-Type": "application/json", "Accept": "application/json"])
        return (200..<300).contains(c) ? d : nil
    }

    static func postForm(_ url: String, _ form: [String: String]) async -> Data? {
        let body = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }
            .joined(separator: "&").data(using: .utf8)
        let (d, c) = await request(url, method: "POST", body: body,
                                   headers: ["Content-Type": "application/x-www-form-urlencoded"])
        return (200..<300).contains(c) ? d : nil
    }

    static func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func write(_ data: Data, to path: String) -> Bool {
        let dir = (path as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        return FileManager.default.createFile(atPath: path, contents: data)
    }

    // 并发下载（每批 16），带 SHA1 校验与镜像回退。
    static func downloadFiles(_ items: [DownloadItem],
                              progress: @escaping (Int, Int) -> Void) async -> Bool {
        if items.isEmpty { progress(0, 0); return true }
        let total = items.count
        var done = 0
        var allOk = true
        let s = Settings.shared
        let batchSize = 16
        var index = 0
        while index < items.count {
            let batch = Array(items[index..<min(index + batchSize, items.count)])
            index += batchSize
            await withTaskGroup(of: Bool.self) { group in
                for it in batch {
                    group.addTask {
                        if FileManager.default.fileExists(atPath: it.path),
                           it.sha1.isEmpty || sha1OfFile(it.path) == it.sha1 {
                            return true
                        }
                        var data = await get(s.mirror(it.url))
                        if data == nil { data = await get(it.url) }
                        guard let d = data else { return false }
                        if !it.sha1.isEmpty && sha1Hex(d) != it.sha1 { return false }
                        return write(d, to: it.path)
                    }
                }
                for await ok in group {
                    done += 1
                    if !ok { allOk = false }
                    progress(done, total)
                }
            }
        }
        return allOk
    }

    static func sha1OfFile(_ path: String) -> String {
        guard let d = FileManager.default.contents(atPath: path) else { return "" }
        return sha1Hex(d)
    }
}