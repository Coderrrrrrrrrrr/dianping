# 小众点评 · 进度记录（续接用）

> 最后更新：2026-12-09 01:25（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**服务端已上线（HTTPS）、管理后台可用、APK 1.0.0(1) 已构建并发布**；客户端代码完成但**尚未在真机/模拟器上跑过一次**；等用户提供 3 个 Key 后重新打包发版。

## 已完成

| 项 | 状态 | 证据 / 位置 |
|---|---|---|
| 需求确认（两轮反问） | ✅ | `docs/DESIGN.md` |
| 服务端 FastAPI（API、AI 队列、管理后台） | ✅ 测试通过 | `server/`，`pytest` 3 passed |
| 部署到腾讯云 106.54.232.48（Docker + 宝塔 nginx） | ✅ | `https://xz.justbuy.cloud/api/health` → `{"ok":true}` |
| HTTPS 证书 + 自动续期 + 每日备份 | ✅ | 证书到期 2027-03-08；cron `certbot renew`；`xz-backup.timer` |
| 管理后台 | ✅ | `https://xz.justbuy.cloud/admin`，账号 `admin`，密码在 `deploy/.secret/admin-password.txt` |
| Flutter 客户端全部页面 | ✅ 代码完成，analyzer 无 error | `app/lib/` |
| 构建链路（AGP 9 / Gradle 9.3.1 / JDK 25 / 插件补丁） | ✅ | `deploy/scripts/build-apk.ps1` |
| 签名 release APK 1.0.0(1) | ✅ 已发布 | `release/xiaozhong-1.0.0-1-arm64.apk`，下载 `https://xz.justbuy.cloud/apks/1-33804ecffba1e14ac3de97047f1716ae.apk` |
| App 内更新接口 | ✅ | `/api/app/latest?version_code=0` 返回 1.0.0 |
| 文档 | ✅ | DESIGN / OPERATIONS / USER_GUIDE / README |
| git | ✅ | 3 次提交，工作区干净 |

## 待办（按顺序）

1. **等用户给 3 个 Key**（已发消息说明）：
   - 智谱 API Key → `deploy/scripts/set-env.ps1 -Name XZ_AI_API_KEY -Value "..."` → 重启容器（脚本自动）
   - 百度地图服务端 AK → `set-env.ps1 -Name XZ_BAIDU_SERVER_AK -Value "..."`
   - 百度地图 Android 端 AK → 写入 `app/android/baidu.properties`（`release.ak=` / `debug.ak=`，模板 `baidu.properties.example`）→ 重新打包发版
2. **客户端运行验证**（一次都没跑过！）：
   - 首选三星 S8（数据线不稳定，建议插几秒后 `adb tcpip 5555` 改 Wi-Fi 调试）；包名 `com.xiaozhong.dianping`，Activity `com.xiaozhong.xiaozhong_dianping.MainActivity`。
   - 备选模拟器：AVD `xz36`（Android 36.1 x86_64，`E:\AndroidProjects` 的 emulator/系统镜像通过 junction 挂到 `D:\AndroidSDK\emulator`、`D:\AndroidSDK\system-images\android-36.1`）。
     **坑**：`-no-window` 无头模式下 SurfaceFlinger 的 RegionSampling 线程每 8 秒 SIGABRT → system_server 反复重启，`am start` 报 "Activity class does not exist"/"Broken pipe"；`-gpu host` 在 AMD RX 5700 XT 上同样崩。最后一次尝试是**带窗口 + `-gpu swiftshader_indirect -memory 2048 -cores 4`**，结果未确认（本次收工时仍在等）。启动命令：
     `D:\AndroidSDK\emulator\emulator.exe -avd xz36 -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot -memory 2048 -cores 4`
     稳定判断：`adb -e shell pidof system_server` 20 秒内不变、logcat 无 `Fatal signal`。
   - 验证清单：登录页渲染 → 注册（真实姓名必填）→ 首页热门/最新 → 写点评（搜店/手动录入）→ 店铺页 → 想去/去过 → 消息 → 我的 → 检查更新。截图用 `deploy/scripts/emu.ps1 -Shot 名字 [-Tap x y] [-Type 文本] [-Key BACK] [-Launch] [-Log]`。
   - 已知预期：没填 Key 时地图是空格子、AI 分数显示"暂无评分"、百度地点搜不到（可手动录入）。
3. 填完 Key 后：`deploy/scripts/build-apk.ps1` → `deploy/scripts/publish-apk.ps1 -Apk release\... -VersionName 1.0.1 -VersionCode 2 -Notes "..."`（先把 `app/pubspec.yaml` 的 version 改为 `1.0.1+2`）。
4. 真机验证通过后，把 goal 标记完成（`update_goal action=complete`）；goal 文本里写的还是阿里云 47.109.27.231，实际已按用户要求改为腾讯云（目标编辑需用户在场时进行）。

## 本机构建/运行的特殊处理（已落地，换机器要重做）

- `deploy/scripts/patch-plugins.ps1`：百度地图插件 & flutter_image_compress_common 的 compileSdk 35/34 → 36。
- `deploy/scripts/fetch-platform.py` / `fetch-cmake.py`：通过 `redirector.gvt1.com`（走 Clash 7890）补装 platform 34/35、CMake 3.22.1（dl.google.com 直连和腾讯镜像都拿不到）。
- `app/android/gradle.properties`：`android.enableJetifier=true`、`kotlin.incremental=false`、`android.builder.sdkDownload=false`、`force-version-code-ignoring-abi=true`。
- `~/.gradle/init.d/xz-mirrors.gradle.kts`：阿里云 Maven 镜像优先（settings 级）。
- `deploy/scripts/flutter.ps1`：国内镜像；`-Proxy` 时给 JVM 加 Clash 代理。调用务必用脚本（直接 `flutter` 会因沙箱/镜像问题卡住）。
- 奇怪现象：`server\.venv` 里的 python 写不了 `D:\AndroidSDK`（PermissionError），但 `C:\ProgramData\Accio\...\python.exe` + `PYTHONPATH=server\.venv\Lib\site-packages` 可以——脚本已按此写。
- PowerShell 内联命令偶尔出现引号被解析器吃掉的问题：复杂操作一律写成 `.ps1` 文件再 `powershell -ExecutionPolicy Bypass -File` 执行。

## 服务器信息（也在 deploy/.secret/，已 git 忽略）

- 腾讯云 `106.54.232.48` root / 密码在 `deploy/.secret/ssh.txt` 第 1 行（第 2 行是阿里云 47.109.27.231，闲置）。
- 应用目录 `/opt/xiaozhong/`（`.env`、`data/`、`container.sh`、`runtime=docker`、`port=8010`），nginx 配置 `/www/server/panel/vhost/nginx/xiaozhong.conf`。
- 阿里云那份：备案在腾讯云导致整个 justbuy.cloud 被阿里云拦截（含 battle.justbuy.cloud），已改用腾讯云。

## 明天的第一句话建议

「继续小众点评：先读 PROGRESS.md，然后启动带窗口的模拟器确认 system_server 稳定，装 x86_64 APK 跑一遍验证清单并截图。」
