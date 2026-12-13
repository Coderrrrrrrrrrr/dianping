# 小众点评 · 进度记录

> 最后更新：2026-12-13 14:25（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/DESIGN.md`（设计；§10 是已确认的 v2 方案，§10.8-5 记录 AI 评分暂缓）和 `docs/OPERATIONS.md`（部署/打包/真机调试）。

## 下一步（断点 3：v1.3.0 客户端缓存）

1. **断点 1 + 断点 2 已完成并上线（2026-12-13）**：线上为 `v1.2.0(9)`，稳定版 `1.1.1(7)` 并存；服务端已部署 v1.2.0（pytest 15/15），S8 真机双视角验证通过。
2. **AI 评分暂缓（Administrator 2026-12-13 指示）**：AI 评分不是当前重点，先略过，待后期确定 AI 的使用时机再完善。服务端 AI 管线保留不动（有分数时客户端正常显示），客户端已弱化：无分数不占位、不显示「AI 评分中」、详情页不再轮询；后续开发不要把 AI 评分当作功能依赖或验收项。
3. **断点 3 待做（v1.3.0 客户端缓存）**：
   - 「我的 → 缓存与离线」：温和引导授权开关（首次说明 + 可随时关闭，关闭则纯在线请求）；
   - 按「当前登录用户 + 板块/类目」本机缓存（服务端下发的私密点已是脱敏数据，本机不存他人真实私密坐标）；
   - 进板块/类目/地图先渲染本机缓存秒开，后台用 `GET /api/sync/versions`（约 200B）比对版本，一致则零正文流量，落后则用 `GET /api/shops/snapshot?group=…|category_id=…`（带 `ETag/304`）整体刷新该板块/类目；
   - 缓存管理页：按四大板块与二级类目逐行显示条数/占用，可单独清空 + 全部清空；
   - S8 验证（飞行模式秒开 / 版本变更自动刷新 / 按类目清空）→ 发版 `1.3.0(10)` → 双版本修剪 → 推 `dev`。

## 一句话现状

**线上 `v1.2.0(9)`**（`https://xz.justbuy.cloud/apks/9-9269fe3215c42f8a51eafc189e2401df.apk`，稳定版 `1.1.1(7)` 并存，服务器与本地 `release/` 均已按双版本规则清理）。四大板块、两级类目、公开/私密（城市级 🔒 模糊 + 后台透明）、板块专属字段、板块筛选与分色地图图钉均已真机验证；地图与测试数据已清空。

## 本轮（2026-12-13 断点 2）

- **服务端部署**：`deploy.ps1 -SkipSetup` 上线 v1.2.0，线上验证 `/api/groups`（4 板块 23 类目）、`/api/sync/versions`、`/api/shops/map?mode=v2`、后台概览/店铺/品类页均正常。
- **服务端补充**：
  - `reviews.latest` 与 `me/favorites` 新增 `group` 板块筛选；`review()` 的 `shop` 字段补充 `group / price_label / visibility / is_fuzzed`，客户端据此显示价格语义（人均 / 门票 / 参考单价）与私密标识。
  - `ReviewIn.price_per_person` 允许 `0`（免费景点 / 免费露营）。
  - Android 8 不显示的 emoji（🧭 🧰 🛖 🧸 🧺）在 `seed.py` 启动时自动替换为兼容 emoji（🎡 🔧 🎪 🎠 📦）并 bump 版本号。
  - `test_v12.py` 新增板块筛选 / 免费价格 / 点评内隐私标识测试，pytest **15 passed**。
- **客户端（Flutter）**：
  - `models.dart`：新增 `GroupDef / GroupField`，`Shop` 增加 `group / visibility / isFuzzed / meta / createdBy / canEdit`，`lat/lng` 改为可空；`MapMarker` 支持 `place / private_city`。
  - `theme.dart`：四大板块配色、图标、名称工具（`XZColors.forGroup / iconForGroup / emojiForGroup`）。
  - 首页：四板块切换 + 板块入口卡片 + 二级类目条 + 板块内热门/最新动态；列表页两级筛选（板块 → 类目）+ 城市筛选；清单页按板块筛选且按钮文案随板块变化（溯源为「关注货源 / 实地验过」）。
  - 添加/编辑地点：板块 → 类目选择、可见范围分段控件（溯源默认私密，带防泄密提醒）、按板块动态渲染专属字段（玩乐：最佳时段/门票/交通/适合人群；溯源：主营产品/环节/交易方式/应季；敏感联系方式单独分区），私密时城市必填。
  - 详情页：私密横幅、板块专属信息卡、模糊态只显示城市（无地址/导航/地图/电话），写点评页按板块提示语与价格语义（`门票 / 花费 免费`）。
  - 地图：按板块筛选图层条、分色 PNG 图钉（`assets/markers/pin_*.png`）、他人私密点合并为城市中心紫色 🔒 图钉与「昆明市 · N 个私密地点」卡片（仅显示城市 + 涉及产品）。**修复了地图不显示图钉的问题**：`flutter_baidu_mapapi_map` 在 Android 上 `icon` 与 `iconData` 都为空时会静默丢弃 marker，必须用 `BMFMarker.icon` 传资源图；同时给 marker 设置 `BMFTitleOptions` 名称标签。`input swipe x y x y 80` 可稳定触发 marker 点击（旧 `input tap` 不触发）。
  - AI 弱化：`ScoreBadge` 无分数时不渲染；移除详情页 AI 轮询与「AI 评分中」等文案；登录页/关于页文案改为「吃喝 · 玩乐 · 溯源 · 实用」。
- **真机验证（S8）**：发布者视角（完整地址/导航/联系方式/编辑按钮/自己的私密点正常落图）与第三方视角（`@emutest`：列表 🔒 卡片、详情城市级模糊态、地图城市级 🔒 标记与卡片）均通过；服务端双账号脚本 12 项隐私断言全部通过（含按地址/区县反查、半径、legacy 地图）。
- **发版**：构建并发布 `1.2.0(9)`（arm64 + universal），`prune-apks.py --yes` 删除 `1.1.2(8)` 释放 142 MB，本地 `release/` 同步清理；测试店铺/测试账号已删除，地图恢复为空；S8 恢复搜狗输入法与 120s 熄屏。

## v2 规划要点（详见 DESIGN.md §10）

- 四大板块：吃喝 / 玩乐 / 溯源供应链 / 实用生活，两级类目，各有 AI 维度、价格语义和场景字段。
- 隐私：`shops.visibility`（public / private），溯源默认私密；对外只给城市级信息，坐标/地址/联系方式不下发；模糊坐标用城市官方中心点，后台透明。
- 客户端优先缓存：征得用户允许后把已逛板块数据缓存在手机本机（按用户 + 板块/类目隔离），用 200B `/api/sync/versions` 比对版本——本机已是最新则秒开零正文流量，无缓存或有更新再增量拉取；「缓存管理」支持按类目查看大小并清空。
- 地图：存储与渲染解耦，基于本地缓存或视野按需绘制（低缩放只画城市气泡，zoom ≥ 13 画视野内单点，上限 200），增量更新 + SDK 原生聚合 + 分色图钉 + 图层开关 + 底部抽屉。
- AI 评分：暂缓，待 Administrator 确定使用时机。
- 节奏：~~第 0 步运维止血（已完成）~~ → ~~v1.2.0 全类目 + 隐私 + 增量同步协议（已完成）~~ → v1.3.0 客户端缓存 + 地图性能 → v1.4.0 建点玩法 → v1.5.0 溯源链 + 专题地图。

## 上轮（2026-12-12）

- **定位 162 彻底破案并修复**（真机 S8 验证通过）：
  - 根因不是 AK 权限，而是 NDK 28 的 `llvm-strip` 在 `strip*DebugSymbols` 阶段把百度定位库 `liblocSDK8b.so` 原本放在段头索引 0 的 `SHT_DYNAMIC` 改写成了 `SHT_NULL`，导致 Android 8.0 `linker` 报错 `.dynamic section header was not found`、`com.baidu.location.Jni.encode()` 加载失败，服务器无法解密请求返回 162。
  - 修复：`app/android/app/build.gradle.kts` 增加 `packaging { jniLibs { keepDebugSymbols += setOf("**/liblocSDK8b.so", "**/libBaiduMapSDK_*.so", "**/libindoor.so", "**/libtiny_magic.so") } }`，全 4 个 ABI 验证 `SHT_DYNAMIC` 完整保留。
  - 同时修复 `app/lib/features/shops/shop_source.dart`：Android 百度定位成功时插件把 `locType`（`61` GPS / `161` 网络 / `66` 离线）放进 `errorCode`（原代码只认 `0` 会误判超时）；改用结构化 `loc.pois` 解析附近地点；服务端反地理编码异常时回退到本地 SDK 地址；新增「定位中…」状态提示。
  - 真机实测：点「写点评 → 当前位置新建」2 秒返回当前城市/区县/街道地址/经纬度与 5 个附近地点胶囊，点胶囊填店名创建成功。
- **拉起百度/高德地图导航**（真机 S8 验证通过）：
  - `app/lib/features/map/map_nav.dart`：支持高德双协议（`androidamap://` + `amapuri://`）与腾讯双协议（`qqmap://` + `mapqqmap://`），BD-09 自动转 GCJ-02；当部分国产 ROM 限制应用列表检测导致 `installed.isEmpty` 时给出直拉胶囊兜底；网页版同时提供百度地图与高德地图（`callnative=1`）及复制地址。
  - 真机实测（S8 已装百度地图与高德地图）：点「导航」精准弹出「百度地图」「高德地图」及网页版/复制；点「高德地图」直接进高德驾车路线规划，红标精准落点无偏移；点「百度地图」直接进百度驾车路线规划，红标精准落点无偏移。
- **店铺列表重复显示 bug 修复**（真机 S8 验证通过）：
  - 根因：`shops_page.dart` 中 `initState` 修改 `_initialQueryProvider` 标脏 `shopsFilterProvider` 后立刻调用 `_reset()`，`_loadMore()` 内的 `ref.read(shopsFilterProvider)` 同步重入触发 `ref.listen` 再次 `_reset()`，导致两次请求拿到同一个代次并双倍 `addAll`。
  - 修复：移除冗余 provider 间接层，由 `_ShopsPageState` 直接持有 `ShopsFilter` 状态并在 `didChangeDependencies` 初始化一次，配合显式请求代次与第 1 页覆盖 + ID 去重；真机复测 1 家店准确显示 1 条。

## 已知问题 / 待办

- 地图 marker 点击需用 `input swipe x y x y 80`（`input tap` 在百度地图 TextureView 上不触发）；真手指点击未单独验证。
- 地图当前仍为「全量图钉 + 首次居中」模式（数据量小于 10 时足够）；视野分级 + 增量 + 原生聚合留到断点 4（v1.3.0 地图性能）。
- 写点评页从首页进入时「换一处」会丢失 `group` 参数（小问题，断点 3 顺手修）。
- 高德地点页链接目前靠百度候选，用户若有高德 Web 服务 Key 可精确解析：`set-env.ps1 -Name XZ_AMAP_WEB_KEY -Value …`。
- 腾讯地图分享链接未做（用户暂无样本）。
- GitHub `main` 分支仍停在 `v1.1.1`（`8f7c4a8`），最新代码在 `dev/<日期>`，待用户同意后再决定是否合并进 `main`。

## 速查

- **GitHub 备份**：`powershell -ExecutionPolicy Bypass -File deploy\scripts\backup-github.ps1 -Branch dev/<日期>`（走 Clash 代理与 `deploy/.secret/github-token.txt`）。**未经 Administrator 同意不得推送/覆盖 main**（pre-push 钩子会拒绝）。
- 发版：改 `app/pubspec.yaml` 版本 → `deploy/scripts/build-apk.ps1 -Universal` → `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."` → `python deploy\scripts\prune-apks.py`（先 dry run）→ `--yes`；本地 `release/` 同步只留稳定版 + 最新版。
- 服务端部署：`powershell -ExecutionPolicy Bypass -File deploy\scripts\deploy.ps1 -SkipSetup`；pytest 用 `server\.venv\Scripts\python.exe -m pytest -q`（直接跑 `pytest.exe` 会找不到 `app` 模块）。
- Flutter：`powershell -ExecutionPolicy Bypass -File deploy\scripts\flutter.ps1 analyze|build ...`（`D:\flutter\flutter\bin\flutter.bat`）。
- 真机 Wi-Fi adb：插线后 `adb -s 98899a32564d445548 tcpip 5555`，读 `wlan0` IP 再 `adb connect <IP>:5555`（当前 `192.168.2.102:5555`）；启动用 `monkey -p com.xiaozhong.dianping -c android.intent.category.LAUNCHER 1`（MainActivity 不在包根目录，`am start -n` 会报错）；输入中文先 `ime set com.android.adbkeyboard/.AdbIME`，用 `am broadcast -a ADB_INPUT_TEXT --es msg "文字"`（链接里的 `&` 要写成 `\&`）；熄屏会黑屏截图，`settings put system screen_off_timeout 600000`，用完改回 120000；定位需 `settings put secure location_enabled 1` 并 `pm grant … ACCESS_FINE_LOCATION`。
- 截图：`screencap -p /sdcard/_xz_shot.png` + `adb pull`（PowerShell 重定向会损坏 PNG）。
- 百度地图点击用 `input swipe x y x y 80`，`input tap` 不识别。
