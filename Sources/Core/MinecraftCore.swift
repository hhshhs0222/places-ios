import Foundation

// Minecraft 启动核心：清单、版本解析合并、依赖下载、参数拼装。
final class MinecraftCore: ObservableObject {
    static let shared = MinecraftCore()
    private var manifestCache: [[String: Any]] = []

    func fetchManifest() async -> [VersionEntry] {
        let s = Settings.shared
        let url = "https://piston-meta.mojang.com/mc/game/version_manifest_v2.json"
        var data = await Net.get(s.mirror(url))
        if data == nil { data = await Net.get(url) }
        guard let d = data,
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let versions = obj["versions"] as? [[String: Any]] else { return [] }
        manifestCache = versions
        let installed = Set(installedVersions().map { $0.id })
        return versions.map { v in
            VersionEntry(id: v["id"] as? String ?? "",
                         type: v["type"] as? String ?? "",
                         url: v["url"] as? String ?? "",
                         releaseTime: v["releaseTime"] as? String ?? "",
                         installed: installed.contains(v["id"] as? String ?? ""))
        }
    }

    func installedVersions() -> [VersionEntry] {
        let s = Settings.shared
        let dirs = (try? FileManager.default.contentsOfDirectory(atPath: s.versionsDir)) ?? []
        return dirs.filter { FileManager.default.fileExists(atPath: s.versionsDir + "/\($0)/\($0).json") }
            .map { VersionEntry(id: $0, type: "release", url: "", releaseTime: "", installed: true) }
    }

    func manifestUrl(for id: String) -> String {
        for v in manifestCache where (v["id"] as? String) == id { return v["url"] as? String ?? "" }
        return ""
    }

    func resolveVersionJson(_ id: String) async -> [String: Any]? {
        let s = Settings.shared
        let path = s.versionsDir + "/\(id)/\(id).json"
        var obj: [String: Any]?
        if let d = FileManager.default.contents(atPath: path) {
            obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        }
        if obj == nil {
            var url = manifestUrl(for: id)
            if url.isEmpty { return nil }
            var data = await Net.get(s.mirror(url))
            if data == nil { data = await Net.get(url) }
            guard let d = data else { return nil }
            obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
            _ = Net.write(d, to: path)
        }
        guard var o = obj else { return nil }
        if let parent = o["inheritsFrom"] as? String, !parent.isEmpty {
            guard let p = await resolveVersionJson(parent) else { return nil }
            o = merge(child: o, parent: p)
        }
        return o
    }

    private func merge(child: [String: Any], parent: [String: Any]) -> [String: Any] {
        var m = parent
        for key in ["mainClass", "assets", "assetIndex", "downloads", "javaVersion", "type", "minecraftArguments"] {
            if let v = child[key] { m[key] = v }
        }
        m["id"] = child["id"]
        let pa = parent["arguments"] as? [String: Any] ?? [:]
        let ca = child["arguments"] as? [String: Any] ?? [:]
        var jvm = pa["jvm"] as? [Any] ?? []
        jvm += ca["jvm"] as? [Any] ?? []
        var game = pa["game"] as? [Any] ?? []
        game += ca["game"] as? [Any] ?? []
        if !jvm.isEmpty || !game.isEmpty { m["arguments"] = ["jvm": jvm, "game": game] }
        var libs = child["libraries"] as? [Any] ?? []
        libs += parent["libraries"] as? [Any] ?? []
        m["libraries"] = libs
        return m
    }

    private func osName() -> String { "osx" }   // iOS 沿用 osx 规则分支（LWJGL natives 用 iOS 专库）
    private func rulesAllow(_ rules: Any?) -> Bool {
        guard let arr = rules as? [[String: Any]] else { return true }
        var allow = true
        for r in arr {
            var match = true
            if let os = r["os"] as? [String: Any], let name = os["name"] as? String, name != osName() { match = false }
            if let feats = r["features"] as? [String: Any] {
                for (_, v) in feats where (v as? Bool) == true { match = false }
            }
            if match { allow = (r["action"] as? String) == "allow" }
        }
        return allow
    }

    func downloadVersionFiles(_ merged: [String: Any], id: String,
                              progress: @escaping (Int, Int) -> Void) async -> Bool {
        let s = Settings.shared
        var items: [DownloadItem] = []
        let downloads = merged["downloads"] as? [String: Any] ?? [:]
        if let client = downloads["client"] as? [String: Any] {
            items.append(DownloadItem(url: client["url"] as? String ?? "",
                                      path: s.versionsDir + "/\(id)/\(id).jar",
                                      sha1: client["sha1"] as? String ?? "",
                                      size: client["size"] as? Int ?? 0))
        }
        for lv in merged["libraries"] as? [Any] ?? [] {
            guard let lib = lv as? [String: Any], rulesAllow(lib["rules"]) else { continue }
            let dl = lib["downloads"] as? [String: Any] ?? [:]
            if let art = dl["artifact"] as? [String: Any], let p = art["path"] as? String, !p.isEmpty {
                items.append(DownloadItem(url: art["url"] as? String ?? "",
                                          path: s.librariesDir + "/" + p,
                                          sha1: art["sha1"] as? String ?? "",
                                          size: art["size"] as? Int ?? 0))
            }
        }
        let assetId = (merged["assetIndex"] as? [String: Any])?["id"] as? String ?? ""
        if let ai = merged["assetIndex"] as? [String: Any] {
            items.append(DownloadItem(url: ai["url"] as? String ?? "",
                                      path: s.assetsDir + "/indexes/\(assetId).json",
                                      sha1: ai["sha1"] as? String ?? "", size: ai["size"] as? Int ?? 0))
        }
        if !(await Net.downloadFiles(items, progress: progress)) { return false }
        // 资源对象
        let indexPath = s.assetsDir + "/indexes/\(assetId).json"
        if let d = FileManager.default.contents(atPath: indexPath),
           let idx = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let objs = idx["objects"] as? [String: Any] {
            var assetItems: [DownloadItem] = []
            for (_, v) in objs {
                guard let o = v as? [String: Any], let hash = o["hash"] as? String, hash.count >= 2 else { continue }
                let sub = String(hash.prefix(2))
                assetItems.append(DownloadItem(url: "https://resources.download.minecraft.net/\(sub)/\(hash)",
                                               path: s.assetsDir + "/objects/\(sub)/\(hash)",
                                               sha1: hash, size: o["size"] as? Int ?? 0))
            }
            if !(await Net.downloadFiles(assetItems, progress: progress)) { return false }
        }
        return true
    }

    func ensureVanilla(_ id: String, url: String, progress: @escaping (Int, Int) -> Void) async -> Bool {
        let s = Settings.shared
        let jsonPath = s.versionsDir + "/\(id)/\(id).json"
        if !FileManager.default.fileExists(atPath: jsonPath) {
            let u = url.isEmpty ? manifestUrl(for: id) : url
            if u.isEmpty { return false }
            var data = await Net.get(s.mirror(u))
            if data == nil { data = await Net.get(u) }
            guard let d = data else { return false }
            _ = Net.write(d, to: jsonPath)
        }
        guard let merged = await resolveVersionJson(id) else { return false }
        return await downloadVersionFiles(merged, id: id, progress: progress)
    }

    func requiredJavaMajor(_ merged: [String: Any]) -> Int {
        (merged["javaVersion"] as? [String: Any])?["majorVersion"] as? Int ?? 8
    }

    // 拼装游戏参数（JVM 启动由原生桥接处理）
    func buildGameArgs(_ merged: [String: Any], id: String, account: Account) -> [String] {
        let s = Settings.shared
        let workingDir = s.workingDir(id)
        let assetId = (merged["assetIndex"] as? [String: Any])?["id"] as? String ?? (merged["assets"] as? String ?? "")
        var cp: [String] = []
        for lv in merged["libraries"] as? [Any] ?? [] {
            guard let lib = lv as? [String: Any], rulesAllow(lib["rules"]) else { continue }
            if let art = (lib["downloads"] as? [String: Any])?["artifact"] as? [String: Any],
               let p = art["path"] as? String, !p.isEmpty {
                cp.append(s.librariesDir + "/" + p)
            }
        }
        cp.append(s.versionsDir + "/\(id)/\(id).jar")
        let subst: [String: String] = [
            "version_name": id, "version_type": merged["type"] as? String ?? "release",
            "game_directory": workingDir, "assets_root": s.assetsDir, "assets_index_name": assetId,
            "auth_player_name": account.name, "auth_uuid": account.uuid,
            "auth_access_token": account.accessToken.isEmpty ? "0" : account.accessToken,
            "user_type": account.userType, "user_properties": account.userProperties.isEmpty ? "{}" : account.userProperties,
            "auth_xuid": account.xuid, "clientid": account.clientId,
            "natives_directory": s.nativesDir(id), "launcher_name": "places", "launcher_version": "1.0",
            "classpath": cp.joined(separator: ":"), "resolution_width": "854", "resolution_height": "480"
        ]
        func sub(_ str: String) -> String {
            var r = str
            for (k, v) in subst { r = r.replacingOccurrences(of: "${\(k)}", with: v) }
            return r
        }
        var game: [String] = []
        if let args = merged["arguments"] as? [String: Any], let g = args["game"] as? [Any] {
            for v in g {
                if let str = v as? String { game.append(sub(str)) }
                else if let o = v as? [String: Any], rulesAllow(o["rules"]) {
                    if let str = o["value"] as? String { game.append(sub(str)) }
                    else if let arr = o["value"] as? [String] { game += arr.map(sub) }
                }
            }
        } else if let old = merged["minecraftArguments"] as? String {
            game += sub(old).split(separator: " ").map(String.init)
        }
        return game
    }

    func classpath(_ merged: [String: Any], id: String) -> String {
        let s = Settings.shared
        var cp: [String] = []
        for lv in merged["libraries"] as? [Any] ?? [] {
            guard let lib = lv as? [String: Any], rulesAllow(lib["rules"]) else { continue }
            if let art = (lib["downloads"] as? [String: Any])?["artifact"] as? [String: Any],
               let p = art["path"] as? String, !p.isEmpty { cp.append(s.librariesDir + "/" + p) }
        }
        cp.append(s.versionsDir + "/\(id)/\(id).jar")
        return cp.joined(separator: ":")
    }
}