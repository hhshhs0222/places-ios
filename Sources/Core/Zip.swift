import Foundation
import Compression

// 零依赖 ZIP 读取/解压（Apple Compression 框架处理 raw DEFLATE）。
enum Zip {
    struct Entry { var name: String; var method: Int; var compSize: Int; var uncompSize: Int; var localOffset: Int; var isDir: Bool }

    private static func u16(_ d: Data, _ o: Int) -> Int { Int(d[o]) | (Int(d[o+1]) << 8) }
    private static func u32(_ d: Data, _ o: Int) -> Int {
        Int(d[o]) | (Int(d[o+1]) << 8) | (Int(d[o+2]) << 16) | (Int(d[o+3]) << 24)
    }

    private static func central(_ z: Data) -> [Entry] {
        let n = z.count
        guard n >= 22 else { return [] }
        var eocd = -1
        let maxBack = min(n, 22 + 65535)
        var i = n - 22
        while i >= n - maxBack {
            if z[i] == 0x50 && z[i+1] == 0x4b && z[i+2] == 0x05 && z[i+3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { return [] }
        let total = u16(z, eocd + 10)
        var pos = u32(z, eocd + 16)
        var entries: [Entry] = []
        for _ in 0..<total {
            guard pos + 46 <= n else { break }
            guard z[pos] == 0x50 && z[pos+1] == 0x4b && z[pos+2] == 0x01 && z[pos+3] == 0x02 else { break }
            let method = u16(z, pos + 10)
            let compSize = u32(z, pos + 20)
            let uncompSize = u32(z, pos + 24)
            let nameLen = u16(z, pos + 28)
            let extraLen = u16(z, pos + 30)
            let commentLen = u16(z, pos + 32)
            let localOffset = u32(z, pos + 42)
            let name = String(data: z.subdata(in: (pos+46)..<(pos+46+nameLen)), encoding: .utf8) ?? ""
            entries.append(Entry(name: name, method: method, compSize: compSize,
                                 uncompSize: uncompSize, localOffset: localOffset, isDir: name.hasSuffix("/")))
            pos += 46 + nameLen + extraLen + commentLen
        }
        return entries
    }

    private static func entryData(_ z: Data, _ e: Entry) -> Data? {
        let off = e.localOffset
        guard off + 30 <= z.count else { return nil }
        let nameLen = u16(z, off + 26)
        let extraLen = u16(z, off + 28)
        let start = off + 30 + nameLen + extraLen
        guard start + e.compSize <= z.count else { return nil }
        let comp = z.subdata(in: start..<(start + e.compSize))
        if e.method == 0 { return comp }
        if e.method == 8 { return inflate(comp, expected: e.uncompSize) }
        return nil
    }

    private static func inflate(_ src: Data, expected: Int) -> Data? {
        let cap = max(expected, 1)
        var dst = Data(count: cap)
        let written = dst.withUnsafeMutableBytes { dstPtr -> Int in
            src.withUnsafeBytes { srcPtr -> Int in
                guard let d = dstPtr.bindMemory(to: UInt8.self).baseAddress,
                      let s = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(d, cap, s, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        if written == 0 && expected > 0 { return nil }
        return dst.prefix(written)
    }

    static func list(_ path: String) -> [String] {
        guard let z = FileManager.default.contents(atPath: path) else { return [] }
        return central(z).map { $0.name }
    }

    static func readEntry(_ path: String, _ name: String) -> Data? {
        guard let z = FileManager.default.contents(atPath: path) else { return nil }
        for e in central(z) where e.name == name { return entryData(z, e) }
        return nil
    }

    @discardableResult
    static func extract(_ path: String, to dest: String, stripPrefix: String = "") -> Bool {
        guard let z = FileManager.default.contents(atPath: path) else { return false }
        try? FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        for e in central(z) {
            var name = e.name
            if !stripPrefix.isEmpty {
                guard name.hasPrefix(stripPrefix) else { continue }
                name = String(name.dropFirst(stripPrefix.count))
            }
            if name.isEmpty { continue }
            if name.contains("..") || name.hasPrefix("/") { continue }
            let target = dest + "/" + name
            if e.isDir || name.hasSuffix("/") {
                try? FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true)
                continue
            }
            guard let data = entryData(z, e) else { return false }
            let dir = (target as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            if !FileManager.default.createFile(atPath: target, contents: data) { return false }
        }
        return true
    }
}