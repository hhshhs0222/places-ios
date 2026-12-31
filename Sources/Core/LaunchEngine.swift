import Foundation

// 启动编排：准备文件 → 选 JRE → 拼 classpath（含紫水晶 libs/cacio）→ 调原生 JVM 桥接。
final class LaunchEngine: ObservableObject {
    static let shared = LaunchEngine()
    @Published var state: LaunchState = .idle
    @Published var log: String = ""

    private func appendLog(_ s: String) {
        DispatchQueue.main.async { self.log += s + "\n" }
    }
    private func setState(_ s: LaunchState) {
        DispatchQueue.main.async { self.state = s }
    }

    private func runtimeJars() -> [String] {
        let rt = Settings.shared.runtimeDir
        var jars: [String] = []
        let fm = FileManager.default
        // libs/ 下全部 jar（launcher.jar、lwjgl.jar、gson 等）
        if let files = try? fm.contentsOfDirectory(atPath: rt + "/libs") {
            for f in files where f.hasSuffix(".jar") { jars.append(rt + "/libs/" + f) }
        }
        // AWT 桥：Java17+ 用 caciocavallo17，Java8 用 caciocavallo
        return jars
    }

    private func cacioJars(major: Int) -> [String] {
        let rt = Settings.shared.runtimeDir
        let dir = major >= 17 ? rt + "/libs_caciocavallo17" : rt + "/libs_caciocavallo"
        var jars: [String] = []
        if let files = try? FileManager.default.contentsOfDirectory(atPath: dir) {
            for f in files where f.hasSuffix(".jar") { jars.append(dir + "/" + f) }
        }
        return jars
    }

    func launch(versionId: String, account: Account) {
        setState(.preparing)
        log = ""
        Task.detached { [weak self] in
            guard let self = self else { return }
            let s = Settings.shared
            let core = MinecraftCore.shared
            self.appendLog("准备 \(versionId) …")
            guard let merged = await core.resolveVersionJson(versionId) else {
                self.setState(.failed("无法解析版本 \(versionId)")); return
            }
            let ok = await core.downloadVersionFiles(merged, id: versionId) { d, t in
                self.setState(.downloading(d, t))
            }
            if !ok { self.setState(.failed("游戏文件下载失败")); return }

            var acc = account
            if acc.type == .microsoft, !acc.refreshToken.isEmpty {
                if let refreshed = await Auth.refreshMicrosoft(acc) {
                    acc = refreshed
                    await MainActor.run {
                        if s.currentAccount >= 0 && s.currentAccount < s.accounts.count {
                            s.accounts[s.currentAccount] = refreshed; s.save()
                        }
                    }
                }
            }

            let major = core.requiredJavaMajor(merged)
            guard let jreHome = JavaRuntimes.jreHome(forMajor: major) else {
                self.setState(.failed("缺少内置 Java \(major) 运行时")); return
            }
            self.appendLog("使用 JRE: \(jreHome)")

            // classpath：游戏依赖 + 紫水晶 libs + cacio
            var cp = core.classpath(merged, id: versionId)
            let extra = self.runtimeJars() + self.cacioJars(major: major)
            if !extra.isEmpty { cp += ":" + extra.joined(separator: ":") }

            // 外置登录注入 authlib-injector
            var jvmExtra: [String] = []
            if acc.type == .yggdrasil, !acc.yggdrasilUrl.isEmpty {
                if let agent = await Auth.ensureAuthlibInjector(acc.yggdrasilUrl) {
                    jvmExtra.append("-javaagent:\(agent)=\(acc.yggdrasilUrl)")
                }
            }
            if !s.jvmArgs.isEmpty {
                jvmExtra += s.jvmArgs.split(separator: " ").map(String.init)
            }

            let mainClass = merged["mainClass"] as? String ?? "net.minecraft.client.main.Main"
            let gameArgs = core.buildGameArgs(merged, id: versionId, account: acc)
            let natives = s.runtimeDir + "/Frameworks"
            let workingDir = s.workingDir(versionId)
            try? FileManager.default.createDirectory(atPath: workingDir, withIntermediateDirectories: true)

            self.appendLog("主类: \(mainClass)")
            self.setState(.running)
            let rc = JVM.launch(withJreHome: jreHome, classpath: cp, mainClass: mainClass,
                                args: gameArgs, workingDir: workingDir,
                                maxMemMB: Int32(s.maxMemory), minMemMB: Int32(s.minMemory),
                                nativesPath: natives, jvmExtra: jvmExtra) { line in
                self.appendLog(line)
            }
            self.setState(rc == 0 ? .exited(0) : .failed("JVM 退出码 \(rc)（详见日志，需实机调试）"))
        }
    }
}