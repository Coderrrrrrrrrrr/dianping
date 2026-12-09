# 小众点评 · 进度记录（续接用）

> 最后更新：2026-12-10 00:10（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**客户端已在模拟器上跑通全部主流程并修完发现的 bug，release 1.0.1(2) 已发布**；还差两样用户输入：有效的智谱 API Key（当前那个 Key 被智谱拒绝）、百度地图 Android 端 AK（用户不会填，已给逐项说明）。拿到后重新打包发 1.0.2 并在 S8 真机上验证。

## 已完成

| 项 | 状态 | 证据 |
|---|---|---|
| 服务端 + 管理后台 | ✅ | `https://xz.justbuy.cloud`，pytest 4 passed（含 **AI 管线端到端测试**：用假智谱响应验证打分→提取人均→店铺汇总→相似推荐→热门榜，Key 一到即可直接用） |
| 腾讯云 Docker + HTTPS + 备份/续期 | ✅ | `/api/health` ok |
| 百度服务端 AK | ✅ 已填 | 地点检索可用（`searchPoi(q, city)`） |
| 模拟器 | ✅ 可用 | AVD `xz35`（Android 35 google_apis x86_64，6G 数据分区），模拟器程序 37.4.3；**Android 36.1 playstore 镜像会触发 SurfaceFlinger `hasReadColorBufferDma` 断言无限重启，别用** |
| 客户端验证 | ✅ 主流程通过 | 登录/注册/首页/店铺详情/写点评（百度地点新建店铺→发布→落到店铺页）/想去/消息/我的/检查更新（截图在 `deploy/.tmp/shots/`） |
| APK | ✅ 1.0.1(2) 已发布 | `https://xz.justbuy.cloud/apks/2-8856fe7e82e0d72ff0729938ad85b72f.apk`，本地 `release/xiaozhong-1.0.1-2-arm64.apk` |
| 文档 | ✅ | DESIGN / OPERATIONS / USER_GUIDE / README |

## 本轮修掉的 bug（模拟器发现）

- 冷启动时主界面先于登录态恢复构建 → 匿名请求 401 → 拦截器误登出：加 `/loading` 启动页；拦截器只对"带当前 token 的请求"做登出；鉴权类 provider 未登录返回空。
- 首页红屏：`SectionTitle` 被直接放进 `CustomScrollView.slivers`（非 sliver）。
- 店铺页点评列表为空：服务端漏了 `GET /api/shops/{id}/reviews`，已补；店铺详情加 `ai_pending`。
- `/shops/new` 被 `/shops/:id` 抢匹配 → 调整路由顺序。
- 百度地点全国搜连锁只返回城市聚合 → 选店页加"城市"输入（记住上次），服务端过滤聚合条目。
- 新建店铺→写点评→发布后回到搜索页 → 改为落到新店铺页。
- 登录 logo 缺字、分类胶囊文字不可见、品类下拉溢出、地图未配置时白块 → 均修。
- 调试包关闭 Impeller（模拟器软件 GL 着色器链接失败），仅影响 debug 构建。
- 后台删除用户外键错误（令牌/评论/店铺引用）→ 级联处理。

## 待办

1. **等用户**：① 重新复制智谱 API Key（用户给的那个以 `（已作废）` 开头、共 45 位，智谱与 z.ai 都返回 401「身份验证失败」，正常 Key 是 32 位 + "." + 16 位 = 49 位，很可能是复制不全；完整 Key 只存在 `deploy/.secret/server.env`，不要写进任何文档）；② 按下面说明在百度控制台创建 Android 端 AK。
2. 拿到 Key：`deploy/scripts/set-env.ps1 -Name XZ_AI_API_KEY -Value "新Key"` → 后台「AI 评分」页「重试全部失败任务」或等下次发版后 `python deploy/scripts/smoke-live.py` 验证出分。
3. 拿到 Android AK：写入 `app/android/baidu.properties`（`release.ak=` / `debug.ak=`，可填同一个）→ `pubspec.yaml` 版本改 `1.0.2+3` → `deploy/scripts/build-apk.ps1` → `publish-apk.ps1 -Apk release\xiaozhong-1.0.2-3-arm64.apk -VersionName 1.0.2 -VersionCode 3` → 模拟器验证地图有图 → S8 真机验证（数据线不稳可插几秒后 `adb tcpip 5555` 改 Wi-Fi）。
4. 验证通过后 `update_goal action=complete`。

## 给用户的百度 Android 端 AK 填写说明（控制台「创建应用」弹窗）

应用类型选 **Android 手机端**（弹窗里有发布版/开发版 SHA1 两个框就说明选对了），然后：
- 应用名称：`小众点评`
- 发布版SHA1：`C4:81:34:AE:45:A4:23:CA:EE:EF:D5:50:93:80:9F:DF:38:BD:DC:46`
- 开发版SHA1：`50:80:A4:7B:EA:77:74:87:5F:EE:CE:BE:AF:A4:B3:25:E6:DA:CD:CD`
- PackageName：`com.xiaozhong.dianping`
- 服务勾选「地图」相关项 → 提交 → 列表里复制 AK 发给我。

## 模拟器操作速查

- 启动（带窗口）：`D:\AndroidSDK\emulator\emulator.exe -avd xz35 -no-audio -no-boot-anim -gpu swiftshader_indirect -no-snapshot -memory 2048 -cores 4`
- 装调试包：`deploy/scripts/emu.ps1 -Install app\build\app\outputs\flutter-apk\app-debug.apk -Serial emulator-5554`
- 驱动/截图：`deploy/scripts/emu-seq.ps1 -Steps "launch;tap:890,160;type:Starbucks;key:66;wait:6;shot:name"`（登录页键盘弹出后密码框在 y≈1118、登录按钮 y≈1300；`back` 会关掉整个页面而不只是键盘）
- adb 不能输中文：测试文本用 ASCII；中文内容走 API（`smoke-live.py`）。

## 其它

- 线上现有数据：用户 `admin`、`emutest`、`emufriend`；店铺 3/4（星巴克太古里店、新东安店，各有 1 条 emutest 的点评，AI 状态为失败/等待 Key）。测试用的 [测试] 店铺与 smoke 用户已删除。
- 模拟器仍在后台运行（任务 `pwsh-f822409f46d4496c`），不用时 `Get-Process qemu* | Stop-Process`。
