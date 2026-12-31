import Foundation
import Combine

final class Settings: ObservableObject {
    static let shared = Settings()

    @Published var gameDirOverride: String = ""
    @Published var javaPath: String = ""          // 空=自动选择内置 JRE
    @Published var maxMemory: Int = 2048          // MB（iOS 内存有限）
    @Published var minMemory: Int = 256
    @Published var jvmArgs: String = ""
    @Published var downloadSource: String = "official"   // official / bmclapi
    @Published var versionIsolation: Bool = true
    @Published var msClientId: String = ""
    @Published var skinUrl: String = "https://littleskin.cn/api/yggdrasil"
    @Published var currentAccount: Int = -1
    @Published var currentVersion: String = ""
    @Published var accounts: [Account] = []

    private var loaded = false

    private init() { load() }

    // ---- 路径 ----
    var documentsDir: String {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
    }
    var dataDir: String { documentsDir + "/places" }
    var gameDir: String { gameDirOverride.isEmpty ? documentsDir + "/minecraft" : gameDirOverride }
    var versionsDir: String { gameDir + "/versions" }
    var assetsDir: String { gameDir + "/assets" }
    var librariesDir: String { gameDir + "/libraries" }
    var instancesRoot: String { gameDir + "/instances" }
    // 内置运行时（由 setup_runtime.sh 嵌入 Resources/Runtime）
    var runtimeDir: String { Bundle.main.bundlePath + "/Runtime" }

    func workingDir(_ id: String) -> String {
        versionIsolation ? versionsDir + "/" + id : gameDir
    }
    func nativesDir(_ id: String) -> String { versionsDir + "/" + id + "/natives" }

    func mirror(_ url: String) -> String {
        guard downloadSource == "bmclapi" else { return url }
        var u = url
        u = u.replacingOccurrences(of: "https://piston-meta.mojang.com", with: "https://bmclapi2.bangbang93.com")
        u = u.replacingOccurrences(of: "https://piston-data.mojang.com", with: "https://bmclapi2.bangbang93.com")
        u = u.replacingOccurrences(of: "https://launchermeta.mojang.com", with: "https://bmclapi2.bangbang93.com")
        u = u.replacingOccurrences(of: "https://libraries.minecraft.net", with: "https://bmclapi2.bangbang93.com/maven")
        u = u.replacingOccurrences(of: "https://resources.download.minecraft.net", with: "https://bmclapi2.bangbang93.com/assets")
        return u
    }

    // ---- 持久化 ----
    private struct Snapshot: Codable {
        var gameDirOverride = "", javaPath = "", jvmArgs = "", downloadSource = "official"
        var msClientId = "", skinUrl = "https://littleskin.cn/api/yggdrasil", currentVersion = ""
        var maxMemory = 2048, minMemory = 256, currentAccount = -1
        var versionIsolation = true
        var accounts: [Account] = []
    }

    func load() {
        let path = dataDir + "/config.json"
        guard let data = FileManager.default.contents(atPath: path),
              let s = try? JSONDecoder().decode(Snapshot.self, from: data) else { return }
        gameDirOverride = s.gameDirOverride; javaPath = s.javaPath; jvmArgs = s.jvmArgs
        downloadSource = s.downloadSource; msClientId = s.msClientId; skinUrl = s.skinUrl
        currentVersion = s.currentVersion; maxMemory = s.maxMemory; minMemory = s.minMemory
        currentAccount = s.currentAccount; versionIsolation = s.versionIsolation; accounts = s.accounts
        if currentAccount >= accounts.count { currentAccount = accounts.isEmpty ? -1 : 0 }
        loaded = true
    }

    func save() {
        var s = Snapshot()
        s.gameDirOverride = gameDirOverride; s.javaPath = javaPath; s.jvmArgs = jvmArgs
        s.downloadSource = downloadSource; s.msClientId = msClientId; s.skinUrl = skinUrl
        s.currentVersion = currentVersion; s.maxMemory = maxMemory; s.minMemory = minMemory
        s.currentAccount = currentAccount; s.versionIsolation = versionIsolation; s.accounts = accounts
        try? FileManager.default.createDirectory(atPath: dataDir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(s) {
            FileManager.default.createFile(atPath: dataDir + "/config.json", contents: data)
        }
    }

    var account: Account? {
        guard currentAccount >= 0 && currentAccount < accounts.count else { return nil }
        return accounts[currentAccount]
    }
}