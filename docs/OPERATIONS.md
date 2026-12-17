# 小众点评 · 交付说明与运维手册

> 项目目录：`E:\PycharmProject\DeepseekHarness\xiaozhong-dianping\`
> 线上地址：App 接口 `https://xz.justbuy.cloud`，管理后台 `https://xz.justbuy.cloud/admin`

## 1. 目录结构

```
app/        Flutter 客户端（Android）
server/     FastAPI 服务端 + 网页管理后台 + AI 评分
deploy/     部署/构建脚本（scripts/）、服务器端脚本（server/）、密钥与服务器信息（.secret/，已 git 忽略）
docs/       DESIGN.md（设计文档）、OPERATIONS.md（本文）
release/    构建产物（APK）与签名证书备份
```

## 2. 服务端

- 运行方式：腾讯云 106.54.232.48，Docker 容器 `xiaozhong`（镜像 `xz/xiaozhong:latest`，基于 python:3.11-slim），监听 127.0.0.1:8010，由宝塔 nginx 反代为 `xz.justbuy.cloud`（HTTPS，Let's Encrypt，每日 3:30/15:30 自动续期）。
- 数据：`/opt/xiaozhong/data/`（`xiaozhong.db` SQLite、`media/` 图片、`apks/` 安装包）。配置：`/opt/xiaozhong/.env`（权限 600）。
- 备份：`xz-backup.timer` 每天 03:30 打包到 `/var/backups/xiaozhong/`，保留 14 天。
- 日志：`docker logs -f xiaozhong`；重启：`systemctl restart xiaozhong`。
- 阿里云 47.109.27.231 上也部署过一份（venv 方式），因域名未在阿里云接入备案被拦截，目前闲置；以后迁移时把 `deploy/.secret/ssh.txt` 第 2 行换成第 1 行即可。

### 发布新版本服务端

```powershell
powershell -ExecutionPolicy Bypass -File deploy\scripts\deploy.ps1            # 打包 + 上传 + 重建容器 + 健康检查
powershell -ExecutionPolicy Bypass -File deploy\scripts\deploy.ps1 -Https     # 首次或证书出问题时重新签发
```

### 修改服务器配置（填 Key、改模型等）

```powershell
powershell -ExecutionPolicy Bypass -File deploy\scripts\set-env.ps1 -Name XZ_AI_API_KEY -Value "xxxx"
powershell -ExecutionPolicy Bypass -File deploy\scripts\set-env.ps1 -Show
```

## 3. 客户端打包与发布

前置（本机已完成）：Flutter 3.47、Android SDK（platform 34/35/36、build-tools 36、NDK 28.2、CMake 3.22.1）、JDK 25、Clash 代理（127.0.0.1:7890）。

```powershell
# 1) 改版本号：编辑 app/pubspec.yaml 的 version: x.y.z+N
# 2) 构建并复制到 release/
powershell -ExecutionPolicy Bypass -File deploy\scripts\build-apk.ps1
# 3) 先装到模拟器 / 真机冷启动走一遍，再发布到服务器（App 内更新可见）
powershell -ExecutionPolicy Bypass -File deploy\scripts\publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "更新说明" [-Force]
```

- `-Force` 把这一版标记为强制更新：旧版 App 弹出的更新框不能关掉，必须升级才能继续用（涉及登录 / 鉴权变更的版本必须加）。
- **顺序是「先验证、后发布」**：2026-12-18 的 `1.5.0(13)` 第一版就是没先冷启动验证就发布了，设备标识生成里一个下标错误让新装 / 升级后的 App 卡在启动页，只得重打重发并删掉坏包。

本机构建的特殊处理（换机器需重做）：
- `deploy/scripts/patch-plugins.ps1`：把百度地图插件、flutter_image_compress_common 写死的 compileSdk 35/34 改为 36（本机只有 36，且 Google 下载源不可达）。
- `deploy/scripts/fetch-platform.py` / `fetch-cmake.py`：通过 Google 下载重定向站（走 Clash 代理）补装 SDK 平台与 CMake。
- `android/gradle.properties`：`android.enableJetifier=true`（百度 SDK 带旧 support 库）、`kotlin.incremental=false`（pub 缓存在 C 盘、项目在 E 盘，跨盘无法增量编译）。
- 用户级 Gradle init 脚本 `~/.gradle/init.d/xz-mirrors.gradle.kts`：阿里云镜像优先。

签名证书：`app/android/keystore/xiaozhong-release.jks`（备份在 `release/keystore-backup/`，**务必另行保管**）。

## 4. 需要填的 Key（都在服务器 .env / Android 配置里，不进代码）

| 名称 | 位置 | 用途 | 怎么拿 |
|---|---|---|---|
| `XZ_AI_API_KEY` | 服务器 .env | 智谱 GLM 打分 | 智谱开放平台 → API Key |
| `XZ_BAIDU_SERVER_AK` | 服务器 .env | 新建店铺时百度地点检索 | 百度地图开放平台 → 应用管理 → **服务端** AK |
| `release.ak` / `debug.ak` | `app/android/baidu.properties`（git 忽略，模板见 `baidu.properties.example`） | App 内百度地图 | 百度地图开放平台 → **Android 手机端** AK，安全码 = `com.xiaozhong.dianping;发布版SHA1` |

填完 Key 后：服务器用 `set-env.ps1`；App 需要重新打包发版。

## 5. 管理后台

地址 `https://xz.justbuy.cloud/admin`，账号 `admin`，初始密码保存在 `deploy/.secret/admin-password.txt`。
修改管理员密码：登录后台 → 「用户」页找到 admin → 「重置密码」，会显示一次性新密码（.env 里的 `XZ_ADMIN_PASSWORD` 只在首次建库时生效）。

功能：概览 · 用户（查看真实姓名/手机/微信、封禁、重置密码、删除、调整积分）· **设备**（设备白名单：批准 / 解绑，概览页有待批准数量）· 店铺（编辑、隐藏、删除、合并重复、**撤销加分**）· 点评（查看 AI 结果、人工改分、隐藏/删除、重新打分）· 品类与维度 · AI 评分（改规则提示词、换模型、一键重打分、失败重试）· App 版本（上传 APK 发布更新、勾选「强制更新」）。

### 设备白名单（`v1.5.0` 起）

- 每个账号只有 1 台已批准设备，同一台设备只能绑定一个账号。朋友换手机：在「设备」页**解绑**旧设备 → 对方在新手机登录后在「设备」页**批准**（批准会自动解绑该账号原来的设备）。
- 部署前已存在的账号，升级后第一台设备自动批准；之后注册的账号首次登录都需要批准。
- 旧版 App（≤ 1.4.0）会被拒绝并提示升级；「检查更新」和下载安装包不受影响。
- **应急关闭**：服务器 `.env` 里加 `XZ_DEVICE_GATE=0` 并重启容器（`docker restart xiaozhong`），整个白名单立即失效，App 回到不校验设备的旧状态；排查完再删掉这行重启即可恢复。

## 6. 真机调试（三星 Galaxy S8）

- Wi-Fi adb：插线后 `adb -s 98899a32564d445548 tcpip 5555`，再 `adb connect 192.168.2.106:5555`（IP 以手机实际 Wi-Fi 为准，`deploy/scripts/find-phone.ps1` 可扫网段）。
- 输入文字：手机默认搜狗拼音会把 adb 输入转成汉字，先 `adb shell ime set com.android.adbkeyboard/.AdbIME`，再 `adb shell am broadcast -a ADB_INPUT_TEXT --es msg "文字"`（支持中文），用完切回搜狗。
- 熄屏会让截图全黑：`adb shell settings put system screen_off_timeout 600000`，用完改回。
- 驱动脚本：`deploy/scripts/emu.ps1`（装包/启动/截图）与 `emu-seq.ps1`（点击/输入/等待/截图步骤）。

## 7. 常见问题

- **AI 评分失败**：后台「AI 评分」页看任务错误；多半是 Key 未填/配额/模型名；改完 `.env` 后 `systemctl restart xiaozhong`。
- **地图空白**：`app/android/baidu.properties` 的 `release.ak` 没填或 SHA1/包名不匹配。
- **新建店铺搜不到地点**：`XZ_BAIDU_SERVER_AK` 未填或配额用尽。
- **服务器磁盘**：腾讯云机器只剩约 9G，注意 `/var/backups/xiaozhong/` 与 `/opt/xiaozhong/data/media/`。
