# 小众点评 · 进度记录

> 最后更新：2026-12-12 15:15（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包/真机调试）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**v1.1.2(8) 已发布并全部真机验证通过**（通用包 `https://xz.justbuy.cloud/apks/8-e81ad2b04f8bcfaf7aaba5d41e38f9cc.apk`）：地图初始为空、店铺由用户「当前位置新建 / 分享链接导入 / 百度搜索」创建；**百度定位 162 报错已彻底破案修复**；店铺详情「导航」面板**真机实测拉起高德地图与百度地图均精准无偏移**；顺手修复了店铺列表重复显示 bug。S8 已装好 1.1.2(8)，测试店铺已清空，手机设置已恢复。

## 本轮（2026-12-12）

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
- **发布与清理**：构建并发布 `1.1.2(8)` 通用包到服务器；删除了测试店铺（地图保持空）；恢复 S8 搜狗输入法与 120s 熄屏时间；代码备份推至 GitHub `dev/2026-12-12`（未触碰 `main`）。

## 上轮（12-10 晚 ~ 12-11 凌晨）

- 需求变更：地图不保留任何预设商店；店铺由用户按当前位置创建或导入高德/百度分享链接；保留百度地点搜索；不做地图长按选点。
- 服务端新增 `server/app/routers/links.py`（`POST /api/geo/import_link`、`GET /api/geo/convert`、`GET /api/geo/reverse_geocode`）与 `server/app/geo.py`（WGS84/GCJ02/BD09 互转）。高德**带坐标**的链接（uri.amap.com/marker|navigation、surl.amap.com 短链）直接解析；高德**地点页**链接（www.amap.com/ssr/place/…）页面无坐标且内部接口反爬，改为按链接里的名字到百度地点库给候选让用户选；可选配置 `XZ_AMAP_WEB_KEY`（高德 Web 服务 Key）后用 place/detail 精确解析。百度 marker / `@墨卡托坐标` / poi+uid / j.map.baidu.com 短链均支持。pytest 10 passed。
- 客户端：选店页与店铺表单新增「当前位置新建」「分享链接导入」；`shop_source.dart`（定位、链接解析、候选选择、预填）。真机验证：分享链接导入 → 候选 → 表单全字段预填 ✓。
- 定位：`geolocator` 在国行 S8（无 Google 服务）拿不到位置 → 改用 `flutter_bmflocation` 3.8.6（百度定位 SDK，BD09 坐标系与地图一致）。踩坑：插件原生端对 `setAgreePrivacy` 不回包（不能 await）；定位 SDK 同样需要 R8 keep 规则（否则 162）；`permission_handler` 需钉 12.0.1（新版要 compileSdk 37）。
- 162 的提示已做成明确文案（AK 未开通定位服务 / 网络问题 / 超时）。
- 删除了全部测试店铺；服务器 `.env` 未改。
- 代码 11 次提交，密钥扫描 clean。

## 已知问题 / 待办

- 地图标记点击（adb 合成点击不触发，真手指未验证）。
- 高德地点页链接目前靠百度候选，用户若有高德 Web 服务 Key 可精确解析：`set-env.ps1 -Name XZ_AMAP_WEB_KEY -Value …`。
- 腾讯地图分享链接未做（用户暂无样本）。
- 真机未点：赞/评论、拍照上传。
- GitHub `main` 分支仍停在 `v1.1.1`（`8f7c4a8`），最新代码在 `dev/2026-12-12`，待用户同意后再决定是否合并进 `main`。

## 速查

- **GitHub 备份**：`powershell -ExecutionPolicy Bypass -File deploy\scripts\backup-github.ps1 -Branch dev/<日期>`（走 Clash 代理与 `deploy/.secret/github-token.txt`）。**未经 Administrator 同意不得推送/覆盖 main**（pre-push 钩子会拒绝）。
- 发版：改 `app/pubspec.yaml` 版本 → `deploy/scripts/build-apk.ps1 -Universal` → `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."`。
- 真机 Wi-Fi adb：插线后 `adb -s 98899a32564d445548 tcpip 5555`，读 `wlan0` IP 再 `adb connect <IP>:5555`（当前 `192.168.2.102:5555`）；输入中文先 `ime set com.android.adbkeyboard/.AdbIME`，用 `am broadcast -a ADB_INPUT_TEXT --es msg "文字"`（链接里的 `&` 要写成 `\&`）；熄屏会黑屏截图，`settings put system screen_off_timeout 600000`，用完改回 120000；定位需 `settings put secure location_enabled 1` 并 `pm grant … ACCESS_FINE_LOCATION`。
- 百度地图点击用 `input swipe x y x y 80`，`input tap` 不识别。
