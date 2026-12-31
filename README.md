# places 启动器 · iOS 版

MOUSTACHE 工作室《我的世界》Java 版启动器的苹果手机版。SwiftUI 界面 + 自研原生 JVM 启动桥接，嵌入「紫水晶 Amethyst-iOS」运行时。

> 本次破例由千问Go 打包：只用自写代码 + 用户分享的紫水晶运行时，未引入其他第三方代码。

## 重要现实（务必先读）

1. **iOS 上运行 Java 版 MC 依赖 JIT**。需自行开启 JIT（巨魔 TrollStore / 侧载 + JIT 启用工具），否则 JVM 无法正常运行。
2. **原生 JVM 桥接（`Sources/Bridge/JVM.m`）为 best-effort 实现，必须实机调试**。它通过 `dlopen` 加载内置 `libjvm.dylib`、按标准 JNI 函数表索引调用 `JNI_CreateJavaVM` 与 `main`。LWJGL/Caciocavallo 的环境变量与渲染窗口接管需对照紫水晶/PojavLauncher 的实际做法在设备上调整。云端无法编译验证 iOS，请以实机表现为准。
3. 交付为**未签名 IPA**，用巨魔/侧载安装。正式上架需苹果开发者签名（由豆包在 Mac 上完成）。

## 目录

```
places-ios/
├── project.yml              # XcodeGen 工程定义
├── setup_runtime.sh         # 嵌入紫水晶运行时
├── Sources/
│   ├── App/                 # 入口
│   ├── Core/                # 配置/网络/启动核心/账号/整合包/JRE选择/启动编排/ZIP
│   ├── Bridge/              # 原生 JVM 桥接（ObjC）
│   ├── Models/ Theme/ Views/# 模型/主题/六页面
│   └── Resources/Assets.xcassets  # 应用图标
└── Resources/Runtime/       # 紫水晶运行时（Frameworks/java_runtimes/libs/cacio）
```

## 构建（豆包在 Mac 上执行）

```bash
brew install xcodegen
# 若 Resources/Runtime 为空，先嵌入运行时：
./setup_runtime.sh /path/to/amethyst.zip
xcodegen generate
xcodebuild -project places.xcodeproj -scheme places \
  -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' \
  CODE_SIGNING_ALLOWED=NO build
# 打包未签名 IPA：把 .app 放进 Payload/ 后 zip 成 .ipa
```

GitHub Actions（`.github/workflows/build-ios.yml`）在 macos-14 上自动完成上述流程并产出 `places-ios-unsigned.ipa`，打 tag 时自动发版。

## 功能

- 真实启动核心：版本清单/解析合并（inheritsFrom）/依赖下载（SHA1 校验）/参数拼装。
- 下载中心：游戏版本（搜索）、官方源 + BMCLAPI 镜像。
- 整合包：Modrinth 搜索安装（Fabric/Quilt 自动）、本地 .mrpack/.zip 导入。
- 账号：微软 Device Code、离线、皮肤站外置登录（authlib-injector，预设 LittleSkin）。
- Java：按游戏版本自动选择内置 JRE（8/17/21/25）。
- 设置：内存滑块、JVM 参数、下载源、版本隔离、Client ID。
- 应用图标：蓝色渐变圆角「p」。

## 运行时许可证（上游）

OpenJDK（GPLv2+CE）、Caciocavallo（GPLv2）、GL4ES（MIT）、MetalANGLE/ANGLE（BSD）、MoltenVK（Apache 2.0）、OpenAL Soft（LGPLv2）、MobileGlues/SPIRV-Cross（MIT/Apache 2.0）、LWJGL（BSD-3）、FreeType（FTL）。复用需保留相应署名与许可。

## 已知限制

- Forge/NeoForge 整合包加载器需手动安装；CurseForge 模组在线下载需 API 密钥。
- 微软登录需自填 Azure Client ID。
- 原生桥接、渲染/输入接管需实机调试，首次启动大概率需调整。

---

内容由 AI 生成