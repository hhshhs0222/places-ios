import Foundation

enum AccountType: Int, Codable {
    case offline = 0, microsoft = 1, yggdrasil = 2
    var label: String {
        switch self {
        case .offline: return "离线账号"
        case .microsoft: return "微软正版"
        case .yggdrasil: return "外置登录"
        }
    }
}

struct Account: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: AccountType = .offline
    var name: String = ""
    var uuid: String = ""
    var accessToken: String = ""
    var refreshToken: String = ""
    var xuid: String = ""
    var clientId: String = ""
    var userType: String = "mojang"
    var yggdrasilUrl: String = ""
    var userProperties: String = ""
}

struct VersionEntry: Identifiable, Equatable {
    var id: String
    var type: String
    var url: String
    var releaseTime: String
    var installed: Bool
}

struct ModrinthHit: Identifiable {
    var id: String
    var title: String
    var description: String
    var downloads: Int
}

enum LaunchState: Equatable {
    case idle, preparing, downloading(Int, Int), running, exited(Int), failed(String)
    var text: String {
        switch self {
        case .idle: return "就绪"
        case .preparing: return "正在准备…"
        case .downloading(let d, let t): return "下载文件 \(d)/\(t)"
        case .running: return "游戏运行中"
        case .exited(let c): return "游戏已退出（\(c)）"
        case .failed(let e): return "失败：\(e)"
        }
    }
}