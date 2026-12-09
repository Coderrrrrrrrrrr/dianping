# 小众点评 · 进度记录（续接用）

> 最后更新：2026-12-10 00:50（Asia/Shanghai）—— 按「深夜暂停」习惯收工
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**三个 Key 全部就位并验证：AI 已接通（glm-4-flash 打出 4.5 分）、百度地点检索可用、百度地图 Android AK 已打进包。** 当前线上最新版 **1.0.3(4) 通用包**。客户端主流程在模拟器上全部验证通过（含 App 内更新全流程）。**唯一未闭环：百度地图在模拟器上仍崩溃（`No configs match configSpec`，模拟器软件 GL 缺少百度要求的 EGL 配置，真机大概率没有）+ 百度鉴权返回 601，需在三星 S8 真机上确认地图。**

## 明天的第一步

把 S8 连上电脑（数据线不稳就插几秒后 `adb tcpip 5555` 改 Wi-Fi），装 `release\xiaozhong-1.0.3-4-arm64.apk`，登录 emutest/emutest123，打开「地图」页和任一店铺详情页：
- 地图正常出图 → 目标基本完成，顺手测点赞/评论/消息，然后 `update_goal action=complete`。
- 仍崩溃 → `adb logcat -d -b crash` 看栈；若仍是 EGL 配置问题，可改用百度插件提供的 `BMFMapWidget` 的 surface 模式或在 AndroidManifest 给 Activity 关 `hardwareAccelerated` 试试；若 601 鉴权失败 → 到百度控制台核对 AK 的包名 `com.xiaozhong.dianping` 与发布版 SHA1 `C4:81:34:AE:45:A4:23:CA:EE:EF:D5:50:93:80:9F:DF:38:BD:DC:46`（用 `keytool -list -v -keystore app\android\keystore\xiaozhong-release.jks` 对照），以及 AK 对应应用的"服务"是否勾了地图。

## 本轮（12-09 晚 ~ 12-10 凌晨）完成

- 智谱 Key（用户重新提供，49 位）写入服务器，`glm-4-flash` 鉴权 200；后台「重试失败任务」后点评 #4 打出 4.5 分。
- Android AK `JBzK…`（完整值只在 `app/android/baidu.properties`）写入并打进 release。
- **App 内更新全流程实测通过**（模拟器 1.0.1 → 1.0.2）：检查更新弹窗 → 下载进度 → 系统「允许安装未知应用」页 → 系统安装器「更新此应用」→ 升级成功 versionName 1.0.2。
- 发现并修复 release 包的致命问题：
  - Flutter 默认给 release 开 R8 混淆/裁剪，百度 SDK 通过 JNI 反射的类被删 → 进店铺页必崩。新增 `app/android/app/proguard-rules.pro`（keep `com.baidu.**`、`vi.com.**` 等）。
  - 百度 SDK 从未初始化（Manifest 用的是 Flutter 默认 Application）→ 新增 `XzApplication.kt`（反射调用 `SDKInitializer.setAgreePrivacy(true)` + `initialize`），Manifest `android:name=".XzApplication"`。日志确认 `Baidu Map SDK initialised`。
  - 更新时重复下载 136 MB → `update_service.dart` 复用已下载包（大小 + SHA256 校验，新增 `crypto` 依赖，`AppVersion.sha256`）。
- 1.0.2(3) 与 1.0.3(4) 通用包均已发布（通用包含 x86_64，便于任何手机安装）；1.0.0~1.0.2 的 release 包进店铺页会崩，**让朋友只装 1.0.3**。
- AI 管线端到端测试（假智谱响应）加入 `server/tests`，4 passed。
- 清理 git 历史中误写入的旧 Key（filter-branch），仓库现无密钥。
- 用户习惯「深夜任务暂停与安全关机」已登记：DSH 定时任务 `schedule-abec4493-…`（每天 00:30 本会话）+ EverOS 记忆。

## 模拟器状态

- 模拟器 AVD `xz35` 已关闭（任务已 kill）。启动命令与驱动方式见下文「模拟器操作速查」。
- 模拟器里当前装的是 1.0.3 x86_64 release（签名同真机 release），账号 emutest/emutest123。

## 已完成总表

| 项 | 状态 | 证据 |
|---|---|---|
| 服务端 + 管理后台 | ✅ | `https://xz.justbuy.cloud`，pytest 4 passed |
| 腾讯云 Docker + HTTPS + 备份/续期 | ✅ | `/api/health` ok |
| 三个 Key | ✅ | AI 打分 4.5；POI 检索；AK 在包内 manifest |
| 客户端主流程 | ✅ 模拟器验证 | 登录/注册/首页/写点评（百度地点建店）/想去/消息/我的/检查更新/安装升级 |
| 百度地图 | ⚠️ 模拟器崩溃（EGL 配置），待真机 | `deploy/.tmp/shots/43_map_fixed.png` |
| APK | ✅ 1.0.3(4) 最新 | `https://xz.justbuy.cloud/apks/4-824f7d2071d70e70ec075468c0208deb.apk` |
| 文档 | ✅ | DESIGN / OPERATIONS / USER_GUIDE / README |
| S8 真机 | ⏳ 需用户连接 | — |

## 模拟器操作速查

- 启动（带窗口）：`D:\AndroidSDK\emulator\emulator.exe -avd xz35 -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot -memory 2048 -cores 4`
- 装包：`deploy/scripts/emu.ps1 -Install <apk> -Serial emulator-5554`（debug 与 release 签名不同，切换需先 `-Uninstall`）
- 驱动/截图：`deploy/scripts/emu-seq.ps1 -Steps "launch;tap:890,160;type:Starbucks;key:66;wait:6;shot:name"`（登录页键盘弹出后密码框 y≈1118、登录按钮 y≈1300；`back` 会关掉整个页面）
- **别用 Android 36.1 playstore 镜像**（SurfaceFlinger 断言崩溃循环）；`-gpu host` 在这台 AMD 显卡上也崩，用 swiftshader。

## 发版速查

1. 改 `app/pubspec.yaml` 版本 → 2. `deploy/scripts/build-apk.ps1 -Universal` → 3. `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."`
