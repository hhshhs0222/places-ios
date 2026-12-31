import Foundation
import CryptoKit

enum Auth {
    static func offlineUuid(_ name: String) -> String {
        var bytes = [UInt8](Insecure.MD5.hash(data: Data(("OfflinePlayer:" + name).utf8)))
        bytes[6] = (bytes[6] & 0x0f) | 0x30
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func makeOffline(_ name: String) -> Account {
        var a = Account()
        a.type = .offline; a.name = name; a.uuid = offlineUuid(name)
        a.accessToken = "0"; a.userType = "mojang"
        return a
    }

    private static func msaToAccount(_ msaAccess: String, _ msaRefresh: String, _ clientId: String) async -> Account? {
        guard let xblData = await Net.postJSON("https://user.auth.xboxlive.com/user/authenticate", [
            "Properties": ["AuthMethod": "RPS", "SiteName": "user.auth.xboxlive.com", "RpsTicket": "d=" + msaAccess],
            "RelyingParty": "http://auth.xboxlive.com", "TokenType": "JWT"]),
            let xbl = try? JSONSerialization.jsonObject(with: xblData) as? [String: Any],
            let xblToken = xbl["Token"] as? String else { return nil }
        let uhs = (((xbl["DisplayClaims"] as? [String: Any])?["xui"] as? [[String: Any]])?.first)?["uhs"] as? String ?? ""
        guard let xstsData = await Net.postJSON("https://xsts.auth.xboxlive.com/xsts/authorize", [
            "Properties": ["SandboxId": "RETAIL", "UserTokens": [xblToken]],
            "RelyingParty": "rp://api.minecraftservices.com/", "TokenType": "JWT"]),
            let xsts = try? JSONSerialization.jsonObject(with: xstsData) as? [String: Any],
            let xstsToken = xsts["Token"] as? String else { return nil }
        guard let mcData = await Net.postJSON("https://api.minecraftservices.com/authentication/login_with_xbox",
            ["identityToken": "XBL3.0 x=\(uhs);\(xstsToken)"]),
            let mc = try? JSONSerialization.jsonObject(with: mcData) as? [String: Any],
            let mcToken = mc["access_token"] as? String else { return nil }
        // 档案（带令牌）
        guard let url = URL(string: "https://api.minecraftservices.com/minecraft/profile") else { return nil }
        var req = URLRequest(url: url); req.setValue("Bearer " + mcToken, forHTTPHeaderField: "Authorization")
        let prof: [String: Any]? = await withCheckedContinuation { cont in
            URLSession.shared.dataTask(with: req) { d, _, _ in
                cont.resume(returning: d.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
            }.resume()
        }
        guard let p = prof, let name = p["name"] as? String, let uuid = p["id"] as? String else { return nil }
        var a = Account()
        a.type = .microsoft; a.name = name; a.uuid = uuid; a.accessToken = mcToken
        a.refreshToken = msaRefresh; a.clientId = clientId; a.userType = "msa"; a.xuid = uhs
        return a
    }

    static func loginMicrosoft(clientId: String, onCode: @escaping (String, String) -> Void) async -> Account? {
        guard !clientId.isEmpty else { return nil }
        guard let dcData = await Net.postForm("https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode",
            ["client_id": clientId, "scope": "XboxLive.signin offline_access"]),
            let dc = try? JSONSerialization.jsonObject(with: dcData) as? [String: Any],
            let deviceCode = dc["device_code"] as? String else { return nil }
        let userCode = dc["user_code"] as? String ?? ""
        let verifyUri = dc["verification_uri"] as? String ?? "https://microsoft.com/devicelogin"
        let interval = max(1, dc["interval"] as? Int ?? 5)
        onCode(userCode, verifyUri)
        let deadline = Date().addingTimeInterval(Double(dc["expires_in"] as? Int ?? 900))
        while Date() < deadline {
            try? await Task.sleep(nanoseconds: UInt64(interval) * 1_000_000_000)
            guard let tokData = await Net.postForm("https://login.microsoftonline.com/consumers/oauth2/v2.0/token",
                ["grant_type": "urn:ietf:params:oauth:grant-type:device_code", "client_id": clientId, "device_code": deviceCode]),
                let tok = try? JSONSerialization.jsonObject(with: tokData) as? [String: Any] else { continue }
            if let access = tok["access_token"] as? String {
                let refresh = tok["refresh_token"] as? String ?? ""
                return await msaToAccount(access, refresh, clientId)
            }
            let err = tok["error"] as? String ?? ""
            if err == "authorization_pending" || err == "slow_down" { continue }
            return nil
        }
        return nil
    }

    static func refreshMicrosoft(_ acc: Account) async -> Account? {
        guard !acc.refreshToken.isEmpty, !acc.clientId.isEmpty else { return nil }
        guard let data = await Net.postForm("https://login.microsoftonline.com/consumers/oauth2/v2.0/token",
            ["grant_type": "refresh_token", "client_id": acc.clientId, "refresh_token": acc.refreshToken,
             "scope": "XboxLive.signin offline_access"]),
            let tok = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let access = tok["access_token"] as? String else { return nil }
        let refresh = tok["refresh_token"] as? String ?? acc.refreshToken
        return await msaToAccount(access, refresh, acc.clientId)
    }

    static func loginYggdrasil(url: String, user: String, pass: String) async -> Account? {
        var base = url
        while base.hasSuffix("/") { base.removeLast() }
        guard let data = await Net.postJSON(base + "/authserver/authenticate", [
            "agent": ["name": "Minecraft", "version": 1], "username": user, "password": pass, "requestUser": true]),
            let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            o["error"] == nil else { return nil }
        let profile = o["selectedProfile"] as? [String: Any] ?? [:]
        var a = Account()
        a.type = .yggdrasil; a.name = profile["name"] as? String ?? ""
        a.uuid = profile["id"] as? String ?? ""; a.accessToken = o["accessToken"] as? String ?? ""
        a.yggdrasilUrl = base; a.userType = "mojang"
        if let props = (o["user"] as? [String: Any])?["properties"],
           let pd = try? JSONSerialization.data(withJSONObject: props) {
            a.userProperties = String(data: pd, encoding: .utf8) ?? ""
        }
        return a
    }

    static func ensureAuthlibInjector(_ skinUrl: String) async -> String? {
        let dest = Settings.shared.dataDir + "/authlib-injector.jar"
        if FileManager.default.fileExists(atPath: dest) { return dest }
        var base = skinUrl
        while base.hasSuffix("/") { base.removeLast() }
        let urls = [base + "/authlib-injector/download",
                    "https://github.com/yushijinhun/authlib-injector/releases/latest/download/authlib-injector.jar"]
        for u in urls {
            if let d = await Net.get(u), d.count > 100000 {
                if Net.write(d, to: dest) { return dest }
            }
        }
        return nil
    }
}