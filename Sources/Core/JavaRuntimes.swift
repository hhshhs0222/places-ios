import Foundation

// 选择内置 iOS JRE（由紫水晶运行时提供，位于 Runtime/java_runtimes）。
enum JavaRuntimes {
    static func jreHome(forMajor major: Int) -> String? {
        let base = Settings.shared.runtimeDir + "/java_runtimes"
        let feat: Int
        if major <= 8 { feat = 8 } else if major <= 11 { feat = 11 }
        else if major <= 17 { feat = 17 } else if major <= 21 { feat = 21 } else { feat = 25 }
        // 精确优先，回退到相邻可用版本
        let candidates = [feat, 17, 21, 8, 25]
        for f in candidates {
            let dir = base + "/java-\(f)-openjdk"
            if FileManager.default.fileExists(atPath: dir) { return dir }
        }
        return nil
    }

    static func libjvmPath(_ jreHome: String) -> String {
        // iOS OpenJDK：lib/server/libjvm.dylib
        let candidates = ["/lib/server/libjvm.dylib", "/lib/jli/libjvm.dylib", "/lib/libjvm.dylib"]
        for c in candidates {
            let p = jreHome + c
            if FileManager.default.fileExists(atPath: p) { return p }
        }
        return jreHome + "/lib/server/libjvm.dylib"
    }

    static func available() -> [Int] {
        let base = Settings.shared.runtimeDir + "/java_runtimes"
        var result: [Int] = []
        for f in [8, 17, 21, 25] {
            if FileManager.default.fileExists(atPath: base + "/java-\(f)-openjdk") { result.append(f) }
        }
        return result
    }
}