import SwiftUI

// ================= 根视图 =================
struct RootView: View {
    var body: some View {
        TabView {
            HomeView().tabItem { Label("主页", systemImage: "house.fill") }
            DownloadView().tabItem { Label("下载", systemImage: "arrow.down.circle.fill") }
            ModpackView().tabItem { Label("整合包", systemImage: "shippingbox.fill") }
            AccountView().tabItem { Label("账号", systemImage: "person.fill") }
            SkinView().tabItem { Label("皮肤", systemImage: "paintbrush.fill") }
            SettingsView().tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
        .accentColor(.pAccent)
    }
}

// ================= 主页 =================
struct HomeView: View {
    @EnvironmentObject var settings: Settings
    @EnvironmentObject var engine: LaunchEngine
    @State private var versions: [String] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 横幅
                VStack(alignment: .leading, spacing: 6) {
                    Text("places").font(.system(size: 34, weight: .heavy)).foregroundColor(.white)
                    Text("经典 · 流畅 · 你的 Minecraft Java 启动器")
                        .font(.system(size: 13)).foregroundColor(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .background(LinearGradient(colors: [.pAccent, .pAccent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                .cornerRadius(18)

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: "当前账号")
                        Text(settings.account?.name ?? "未登录").font(.system(size: 18, weight: .bold))
                        Text(settings.account?.type.label ?? "请到「账号」页添加").font(.system(size: 12)).foregroundColor(.pMuted)
                    }
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: "游戏版本")
                        Picker("版本", selection: $settings.currentVersion) {
                            ForEach(versions, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(MenuPickerStyle())
                        Button("刷新已安装") { versions = MinecraftCore.shared.installedVersions().map { $0.id } }
                            .buttonStyle(GhostButtonStyle())
                    }
                }

                Button(action: launch) {
                    Text(engine.state == .running ? "运行中…" : "启 动 游 戏")
                        .font(.system(size: 19, weight: .heavy))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(engine.state == .running || engine.state == .preparing)

                Text(engine.state.text).font(.system(size: 13)).foregroundColor(.pMuted)

                if case .downloading(let d, let t) = engine.state {
                    ProgressView(value: Double(d), total: Double(max(t, 1)))
                }

                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionTitle(text: "运行日志")
                        ScrollView {
                            Text(engine.log.isEmpty ? "（暂无日志）" : engine.log)
                                .font(.system(size: 11, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 160)
                    }
                }
            }
            .padding(20)
        }
        .background(Color.pBg.ignoresSafeArea())
        .onAppear {
            versions = MinecraftCore.shared.installedVersions().map { $0.id }
            if settings.currentVersion.isEmpty { settings.currentVersion = versions.first ?? "" }
        }
    }

    private func launch() {
        guard let acc = settings.account else { return }
        guard !settings.currentVersion.isEmpty else { return }
        settings.save()
        engine.launch(versionId: settings.currentVersion, account: acc)
    }
}

// ================= 下载 =================
struct DownloadView: View {
    @EnvironmentObject var settings: Settings
    @State private var versions: [VersionEntry] = []
    @State private var keyword = ""
    @State private var status = "点击刷新获取版本清单"
    @State private var busy = false
    @State private var progress: (Int, Int) = (0, 0)

    var filtered: [VersionEntry] {
        versions.filter { keyword.isEmpty || $0.id.localizedCaseInsensitiveContains(keyword) }
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("搜索版本，如 1.20.1", text: $keyword)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                Button("刷新") { load() }.buttonStyle(GhostButtonStyle())
            }
            List(filtered) { v in
                HStack {
                    VStack(alignment: .leading) {
                        Text(v.id).font(.system(size: 15, weight: .medium))
                        Text(v.type + (v.installed ? " · 已安装" : "")).font(.system(size: 11)).foregroundColor(.pMuted)
                    }
                    Spacer()
                    Button(v.installed ? "重装" : "安装") { install(v) }
                        .buttonStyle(GhostButtonStyle()).disabled(busy)
                }
            }
            .listStyle(PlainListStyle())
            if busy { ProgressView(value: Double(progress.0), total: Double(max(progress.1, 1))) }
            Text(status).font(.system(size: 12)).foregroundColor(.pMuted)
        }
        .padding(16)
        .background(Color.pBg.ignoresSafeArea())
        .onAppear { if versions.isEmpty { load() } }
    }

    private func load() {
        status = "获取清单中…"
        Task {
            let vs = await MinecraftCore.shared.fetchManifest()
            await MainActor.run { versions = vs; status = "共 \(vs.count) 个版本" }
        }
    }
    private func install(_ v: VersionEntry) {
        busy = true; status = "安装 \(v.id) …"
        Task {
            let ok = await MinecraftCore.shared.ensureVanilla(v.id, url: v.url) { d, t in
                DispatchQueue.main.async { progress = (d, t) }
            }
            await MainActor.run {
                busy = false; status = ok ? "\(v.id) 安装完成" : "安装失败"
                settings.currentVersion = v.id; settings.save()
            }
        }
    }
}

// ================= 整合包 =================
struct ModpackView: View {
    @State private var keyword = ""
    @State private var hits: [ModrinthHit] = []
    @State private var status = "输入关键词搜索 Modrinth 整合包"
    @State private var busy = false
    @State private var showImporter = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                TextField("搜索整合包", text: $keyword)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                Button("搜索") { search() }.buttonStyle(PrimaryButtonStyle())
            }
            Button("导入本地整合包 (.mrpack/.zip)") { showImporter = true }.buttonStyle(GhostButtonStyle())
            List(hits) { h in
                VStack(alignment: .leading, spacing: 4) {
                    Text(h.title).font(.system(size: 15, weight: .semibold))
                    Text(h.description).font(.system(size: 11)).foregroundColor(.pMuted).lineLimit(2)
                    Button("安装") { install(h.id) }.buttonStyle(GhostButtonStyle()).disabled(busy)
                }
            }
            .listStyle(PlainListStyle())
            if busy { ProgressView() }
            Text(status).font(.system(size: 12)).foregroundColor(.pMuted)
        }
        .padding(16)
        .background(Color.pBg.ignoresSafeArea())
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.zip, .data]) { result in
            if case .success(let url) = result {
                busy = true; status = "导入中…"
                let path = url.path
                Task {
                    let ok = await Modrinth.importLocalZip(path, name: "", progress: { _, _ in })
                    await MainActor.run { busy = false; status = ok ? "导入完成" : "导入失败" }
                }
            }
        }
    }
    private func search() {
        status = "搜索中…"
        Task {
            let r = await Modrinth.search(keyword)
            await MainActor.run { hits = r; status = "找到 \(r.count) 个结果" }
        }
    }
    private func install(_ id: String) {
        busy = true; status = "安装中…"
        Task {
            let ok = await Modrinth.installProject(id, progress: { _, _ in })
            await MainActor.run { busy = false; status = ok ? "安装完成，可在主页启动" : "安装失败" }
        }
    }
}

// ================= 账号 =================
struct AccountView: View {
    @EnvironmentObject var settings: Settings
    @State private var showOffline = false
    @State private var showYgg = false
    @State private var offlineName = ""
    @State private var ygUrl = ""
    @State private var ygUser = ""
    @State private var ygPass = ""
    @State private var msCode = ""
    @State private var msUri = ""
    @State private var showMs = false
    @State private var msg = ""

    var body: some View {
        VStack(spacing: 12) {
            List {
                ForEach(Array(settings.accounts.enumerated()), id: \.element.id) { idx, acc in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(acc.name).font(.system(size: 15, weight: .medium))
                            Text(acc.type.label).font(.system(size: 11)).foregroundColor(.pMuted)
                        }
                        Spacer()
                        if idx == settings.currentAccount { Text("当前").font(.system(size: 11)).foregroundColor(.pAccent) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { settings.currentAccount = idx; settings.save() }
                }
                .onDelete { offsets in
                    settings.accounts.remove(atOffsets: offsets)
                    if settings.currentAccount >= settings.accounts.count { settings.currentAccount = settings.accounts.count - 1 }
                    settings.save()
                }
            }
            .listStyle(PlainListStyle())
            HStack {
                Button("离线账号") { showOffline = true }.buttonStyle(PrimaryButtonStyle())
                Button("微软登录") { microsoft() }.buttonStyle(GhostButtonStyle())
                Button("外置登录") { ygUrl = settings.skinUrl; showYgg = true }.buttonStyle(GhostButtonStyle())
            }
            if !msg.isEmpty { Text(msg).font(.system(size: 12)).foregroundColor(.pMuted) }
        }
        .padding(16)
        .background(Color.pBg.ignoresSafeArea())
        .sheet(isPresented: $showOffline) {
            VStack(spacing: 16) {
                Text("添加离线账号").font(.headline)
                TextField("玩家名", text: $offlineName).textFieldStyle(RoundedBorderTextFieldStyle())
                Button("添加") {
                    if !offlineName.isEmpty {
                        settings.accounts.append(Auth.makeOffline(offlineName))
                        settings.currentAccount = settings.accounts.count - 1; settings.save()
                        offlineName = ""; showOffline = false
                    }
                }.buttonStyle(PrimaryButtonStyle())
                Button("取消") { showOffline = false }.buttonStyle(GhostButtonStyle())
            }.padding(24)
        }
        .sheet(isPresented: $showYgg) {
            VStack(spacing: 14) {
                Text("外置登录（皮肤站）").font(.headline)
                TextField("皮肤站 API", text: $ygUrl).textFieldStyle(RoundedBorderTextFieldStyle())
                TextField("邮箱/用户名", text: $ygUser).textFieldStyle(RoundedBorderTextFieldStyle())
                SecureField("密码", text: $ygPass).textFieldStyle(RoundedBorderTextFieldStyle())
                Button("登录") { yggLogin() }.buttonStyle(PrimaryButtonStyle())
                Button("取消") { showYgg = false }.buttonStyle(GhostButtonStyle())
            }.padding(24)
        }
        .sheet(isPresented: $showMs) {
            VStack(spacing: 14) {
                Text("微软登录").font(.headline)
                Text("在浏览器打开下方网址，输入代码：").font(.system(size: 13)).foregroundColor(.pMuted)
                Text(msUri).font(.system(size: 13)).foregroundColor(.pAccent)
                Text(msCode).font(.system(size: 28, weight: .heavy, design: .monospaced))
                Button("关闭") { showMs = false }.buttonStyle(GhostButtonStyle())
            }.padding(24)
        }
    }

    private func microsoft() {
        let cid = settings.msClientId
        guard !cid.isEmpty else { msg = "请先在设置填写微软 Client ID"; return }
        showMs = true; msCode = "…"; msUri = ""
        Task {
            let acc = await Auth.loginMicrosoft(clientId: cid) { code, uri in
                DispatchQueue.main.async { msCode = code; msUri = uri }
            }
            await MainActor.run {
                showMs = false
                if let a = acc {
                    settings.accounts.append(a); settings.currentAccount = settings.accounts.count - 1
                    settings.save(); msg = "欢迎，\(a.name)"
                } else { msg = "微软登录失败" }
            }
        }
    }
    private func yggLogin() {
        Task {
            let acc = await Auth.loginYggdrasil(url: ygUrl, user: ygUser, pass: ygPass)
            await MainActor.run {
                showYgg = false
                if let a = acc {
                    settings.accounts.append(a); settings.currentAccount = settings.accounts.count - 1
                    settings.save(); msg = "欢迎，\(a.name)"
                } else { msg = "外置登录失败" }
            }
        }
    }
}

// ================= 皮肤站 =================
struct SkinView: View {
    @EnvironmentObject var settings: Settings
    @State private var user = ""
    @State private var pass = ""
    @State private var msg = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "皮肤站地址")
                        TextField("https://littleskin.cn/api/yggdrasil", text: $settings.skinUrl)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                        HStack {
                            Button("LittleSkin") { settings.skinUrl = "https://littleskin.cn/api/yggdrasil"; settings.save() }
                                .buttonStyle(GhostButtonStyle())
                            Button("打开网站") {
                                let u = settings.skinUrl.replacingOccurrences(of: "/api/yggdrasil", with: "")
                                if let url = URL(string: u) { UIApplication.shared.open(url) }
                            }.buttonStyle(GhostButtonStyle())
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(text: "登录皮肤站")
                        TextField("邮箱/用户名", text: $user).textFieldStyle(RoundedBorderTextFieldStyle())
                        SecureField("密码", text: $pass).textFieldStyle(RoundedBorderTextFieldStyle())
                        Button("登录并添加账号") { login() }.buttonStyle(PrimaryButtonStyle())
                        if !msg.isEmpty { Text(msg).font(.system(size: 12)).foregroundColor(.pMuted) }
                    }
                }
                Text("通过 authlib-injector 实现外置登录，可使用自定义皮肤与披风。")
                    .font(.system(size: 12)).foregroundColor(.pMuted)
            }
            .padding(20)
        }
        .background(Color.pBg.ignoresSafeArea())
    }
    private func login() {
        settings.save()
        Task {
            let acc = await Auth.loginYggdrasil(url: settings.skinUrl, user: user, pass: pass)
            await MainActor.run {
                if let a = acc {
                    settings.accounts.append(a); settings.currentAccount = settings.accounts.count - 1
                    settings.save(); msg = "登录成功：\(a.name)"
                } else { msg = "登录失败" }
            }
        }
    }
}

// ================= 设置 =================
struct SettingsView: View {
    @EnvironmentObject var settings: Settings
    var body: some View {
        Form {
            Section(header: Text("内存分配")) {
                VStack(alignment: .leading) {
                    Text("最大内存：\(settings.maxMemory) MB")
                    Slider(value: Binding(get: { Double(settings.maxMemory) }, set: { settings.maxMemory = Int($0); settings.save() }),
                           in: 512...4096, step: 128)
                }
                VStack(alignment: .leading) {
                    Text("最小内存：\(settings.minMemory) MB")
                    Slider(value: Binding(get: { Double(settings.minMemory) }, set: { settings.minMemory = Int($0); settings.save() }),
                           in: 128...2048, step: 64)
                }
            }
            Section(header: Text("启动选项")) {
                TextField("附加 JVM 参数", text: $settings.jvmArgs)
                Picker("下载源", selection: $settings.downloadSource) {
                    Text("官方源").tag("official")
                    Text("BMCLAPI 镜像").tag("bmclapi")
                }
                Toggle("版本隔离", isOn: $settings.versionIsolation)
            }
            Section(header: Text("微软登录")) {
                TextField("Azure Client ID", text: $settings.msClientId)
                Text("微软正版登录需自填 Azure 应用 Client ID（README 有关注册教程）。")
                    .font(.system(size: 11)).foregroundColor(.pMuted)
            }
            Section(header: Text("内置 Java 运行时")) {
                let avail = JavaRuntimes.available()
                Text(avail.isEmpty ? "未检测到运行时（请先运行 setup_runtime.sh 嵌入）"
                     : "可用：" + avail.map { "Java \($0)" }.joined(separator: "、"))
                    .font(.system(size: 12)).foregroundColor(.pMuted)
            }
            Section(header: Text("关于")) {
                Text("places 启动器 · MOUSTACHE 工作室").font(.system(size: 12)).foregroundColor(.pMuted)
                Text("v1.0.0 · iOS 版").font(.system(size: 12)).foregroundColor(.pMuted)
            }
        }
        .onChange(of: settings.downloadSource) { _ in settings.save() }
        .onChange(of: settings.versionIsolation) { _ in settings.save() }
        .onChange(of: settings.msClientId) { _ in settings.save() }
        .onChange(of: settings.jvmArgs) { _ in settings.save() }
    }
}