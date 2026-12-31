import Foundation

enum Modrinth {
    static func search(_ query: String) async -> [ModrinthHit] {
        let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let facets = "[[\"project_type:modpack\"]]".addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = "https://api.modrinth.com/v2/search?query=\(q)&limit=24&facets=\(facets)"
        guard let d = await Net.get(url),
              let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let hits = obj["hits"] as? [[String: Any]] else { return [] }
        return hits.map { h in
            ModrinthHit(id: h["project_id"] as? String ?? "",
                        title: h["title"] as? String ?? "",
                        description: h["description"] as? String ?? "",
                        downloads: h["downloads"] as? Int ?? 0)
        }
    }

    static func sanitizeName(_ name: String) -> String {
        var n = name
        for ch in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"] { n = n.replacingOccurrences(of: ch, with: "_") }
        n = n.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { n = "instance" }
        let s = Settings.shared
        var base = n; var i = 1
        while FileManager.default.fileExists(atPath: s.versionsDir + "/" + n) { n = "\(base)_\(i)"; i += 1 }
        return n
    }

    static func installLoaderProfile(instanceId: String, gameVersion: String,
                                     loaderType: String, loaderVersion: String) async -> Bool {
        let metaUrl: String
        if loaderType == "fabric-loader" {
            metaUrl = "https://meta.fabricmc.net/v2/versions/loader/\(gameVersion)/\(loaderVersion)/profile/json"
        } else if loaderType == "quilt-loader" {
            metaUrl = "https://meta.quiltmc.org/v3/versions/loader/\(gameVersion)/\(loaderVersion)/profile/json"
        } else { return false }
        guard let d = await Net.get(metaUrl),
              var profile = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
        profile["id"] = instanceId
        let s = Settings.shared
        let dir = s.versionsDir + "/" + instanceId
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard let pd = try? JSONSerialization.data(withJSONObject: profile) else { return false }
        _ = Net.write(pd, to: dir + "/\(instanceId).json")
        guard let merged = await MinecraftCore.shared.resolveVersionJson(instanceId) else { return false }
        return await MinecraftCore.shared.downloadVersionFiles(merged, id: instanceId, progress: { _, _ in })
    }

    static func installMrpack(_ path: String, nameHint: String,
                              progress: @escaping (Int, Int) -> Void) async -> Bool {
        let core = MinecraftCore.shared
        _ = await core.fetchManifest()
        guard let indexData = Zip.readEntry(path, "modrinth.index.json"),
              let index = try? JSONSerialization.jsonObject(with: indexData) as? [String: Any] else { return false }
        let name = nameHint.isEmpty ? (index["name"] as? String ?? "modpack") : nameHint
        let instanceId = sanitizeName(name)
        let deps = index["dependencies"] as? [String: Any] ?? [:]
        guard let mcVer = deps["minecraft"] as? String, !mcVer.isEmpty else { return false }
        let s = Settings.shared
        if !(await core.ensureVanilla(mcVer, url: "", progress: progress)) { return false }
        var loaderType = "", loaderVer = ""
        for key in ["fabric-loader", "quilt-loader", "forge", "neoforge"] {
            if let v = deps[key] as? String { loaderType = key; loaderVer = v; break }
        }
        let dstDir = s.versionsDir + "/" + instanceId
        try? FileManager.default.createDirectory(atPath: dstDir, withIntermediateDirectories: true)
        if loaderType == "fabric-loader" || loaderType == "quilt-loader" {
            if !(await installLoaderProfile(instanceId: instanceId, gameVersion: mcVer,
                                            loaderType: loaderType, loaderVersion: loaderVer)) { return false }
        } else {
            FileManager.default.createFile(atPath: dstDir + "/\(instanceId).json",
                contents: FileManager.default.contents(atPath: s.versionsDir + "/\(mcVer)/\(mcVer).json"))
        }
        let workingDir = s.workingDir(instanceId)
        try? FileManager.default.createDirectory(atPath: workingDir, withIntermediateDirectories: true)
        var items: [DownloadItem] = []
        for fv in index["files"] as? [Any] ?? [] {
            guard let f = fv as? [String: Any] else { continue }
            if let env = f["env"] as? [String: Any], (env["client"] as? String) == "unsupported" { continue }
            guard let p = f["path"] as? String, let dls = f["downloads"] as? [String], let first = dls.first else { continue }
            let sha1 = (f["hashes"] as? [String: Any])?["sha1"] as? String ?? ""
            items.append(DownloadItem(url: first, path: workingDir + "/" + p, sha1: sha1, size: f["fileSize"] as? Int ?? 0))
        }
        if !(await Net.downloadFiles(items, progress: progress)) { return false }
        Zip.extract(path, to: workingDir, stripPrefix: "overrides/")
        Zip.extract(path, to: workingDir, stripPrefix: "client-overrides/")
        await MainActor.run { s.currentVersion = instanceId; s.save() }
        return true
    }

    static func installProject(_ projectId: String, progress: @escaping (Int, Int) -> Void) async -> Bool {
        guard let d = await Net.get("https://api.modrinth.com/v2/project/\(projectId)/version"),
              let versions = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return false }
        var fileUrl = "", fileName = ""
        for v in versions {
            for fv in v["files"] as? [Any] ?? [] {
                guard let f = fv as? [String: Any], let fn = f["filename"] as? String, fn.hasSuffix(".mrpack") else { continue }
                fileUrl = f["url"] as? String ?? ""; fileName = fn; break
            }
            if !fileUrl.isEmpty { break }
        }
        if fileUrl.isEmpty { return false }
        guard let pkg = await Net.get(fileUrl) else { return false }
        let tmp = Settings.shared.dataDir + "/tmp/" + fileName
        _ = Net.write(pkg, to: tmp)
        let ok = await installMrpack(tmp, nameHint: "", progress: progress)
        try? FileManager.default.removeItem(atPath: tmp)
        return ok
    }

    static func importLocalZip(_ path: String, name: String, progress: @escaping (Int, Int) -> Void) async -> Bool {
        let entries = Zip.list(path)
        if entries.contains("modrinth.index.json") {
            return await installMrpack(path, nameHint: name, progress: progress)
        }
        let core = MinecraftCore.shared
        _ = await core.fetchManifest()
        let instanceId = sanitizeName(name.isEmpty ? (path as NSString).lastPathComponent : name)
        let s = Settings.shared
        let workingDir = s.versionsDir + "/" + instanceId
        try? FileManager.default.createDirectory(atPath: workingDir, withIntermediateDirectories: true)
        if entries.contains("manifest.json"), let mf = Zip.readEntry(path, "manifest.json"),
           let manifest = try? JSONSerialization.jsonObject(with: mf) as? [String: Any],
           let mcVer = (manifest["minecraft"] as? [String: Any])?["version"] as? String {
            _ = await core.ensureVanilla(mcVer, url: "", progress: progress)
            Zip.extract(path, to: workingDir, stripPrefix: "overrides/")
            FileManager.default.createFile(atPath: workingDir + "/\(instanceId).json",
                contents: FileManager.default.contents(atPath: s.versionsDir + "/\(mcVer)/\(mcVer).json"))
        } else {
            Zip.extract(path, to: workingDir)
        }
        await MainActor.run { s.currentVersion = instanceId; s.save() }
        return true
    }
}