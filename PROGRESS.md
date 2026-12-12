# 小众点评 · 进度记录

> 最后更新：2026-12-11 00:35（Asia/Shanghai）—— 按「深夜暂停」习惯收工
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包/真机调试）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**v1.1.0(6) 已发布**：地图初始为空、店铺只能由用户创建——「分享链接导入」（高德/百度）**真机验证通过**；「使用当前位置创建」代码完成，但百度定位 SDK 返回 **162 鉴权失败**，等用户在百度控制台给 Android AK 勾选「定位」服务后即可用（无需改代码）。

## 明天的第一步

1. 用户确认已在百度控制台给 Android AK `JBzK…` 勾选「定位」。
2. S8（Wi-Fi adb：`192.168.2.106:5555`，`deploy/scripts/emu.ps1 -Install … -Serial 192.168.2.106:5555`）上：写点评 → 「当前位置新建」→ 应自动填入地址/城市/区县 + 附近地点胶囊。若仍 162：让用户核对 AK 的包名/SHA1 是否勾了「定位」且与应用一致；若是 62/63/68 为网络问题。
3. 通过后：发布 1.1.1 或直接收尾；可选优化见文末。

## 本轮（12-10 晚 ~ 12-11 凌晨）

- 需求变更：地图不保留任何预设商店；店铺由用户按当前位置创建或导入高德/百度分享链接；保留百度地点搜索；不做地图长按选点。
- 服务端新增 `server/app/routers/links.py`（`POST /api/geo/import_link`、`GET /api/geo/convert`、`GET /api/geo/reverse_geocode`）与 `server/app/geo.py`（WGS84/GCJ02/BD09 互转）。高德**带坐标**的链接（uri.amap.com/marker|navigation、surl.amap.com 短链）直接解析；高德**地点页**链接（www.amap.com/ssr/place/…）页面无坐标且内部接口反爬，改为按链接里的名字到百度地点库给候选让用户选；可选配置 `XZ_AMAP_WEB_KEY`（高德 Web 服务 Key）后用 place/detail 精确解析。百度 marker / `@墨卡托坐标` / poi+uid / j.map.baidu.com 短链均支持。pytest 10 passed。
- 客户端：选店页与店铺表单新增「当前位置新建」「分享链接导入」；`shop_source.dart`（定位、链接解析、候选选择、预填）。真机验证：分享链接导入 → 候选 → 表单全字段预填 ✓。
- 定位：`geolocator` 在国行 S8（无 Google 服务）拿不到位置 → 改用 `flutter_bmflocation` 3.8.6（百度定位 SDK，BD09 坐标系与地图一致）。踩坑：插件原生端对 `setAgreePrivacy` 不回包（不能 await）；定位 SDK 同样需要 R8 keep 规则（否则 162）；`permission_handler` 需钉 12.0.1（新版要 compileSdk 37）。
- 162 的提示已做成明确文案（AK 未开通定位服务 / 网络问题 / 超时）。
- 删除了全部测试店铺；服务器 `.env` 未改。
- 代码 11 次提交，密钥扫描 clean。

## 已知问题 / 待办

- **百度定位 162**：等用户勾选 AK「定位」服务；若开通后仍 162，可在百度控制台「设置」里检查是否开启了「鉴权码」等限制，或新建一个 Android 端 AK 同时勾选地图+定位。
- 地图标记点击（adb 合成点击不触发，真手指未验证）。
- 高德地点页链接目前靠百度候选，用户若有高德 Web 服务 Key 可精确解析：`set-env.ps1 -Name XZ_AMAP_WEB_KEY -Value …`。
- 腾讯地图分享链接未做（用户暂无样本）。
- 真机未点：赞/评论、拍照上传。

## 速查

- **GitHub 备份**：`git push github HEAD:dev/<日期>`（走 Clash 代理：`git -c http.proxy=http://127.0.0.1:7890 push …`，鉴权头用 `deploy/.secret/github-token.txt`，不要把令牌写进 URL）。**未经 Administrator 同意不得推送/覆盖 main**（pre-push 钩子会拒绝）。
- 发版：改 `app/pubspec.yaml` 版本 → `deploy/scripts/build-apk.ps1 -Universal` → `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."`。
- 真机 Wi-Fi adb：插线后 `adb -s 98899a32564d445548 tcpip 5555`，再 `adb connect 192.168.2.106:5555`；输入中文先 `ime set com.android.adbkeyboard/.AdbIME`，用 `am broadcast -a ADB_INPUT_TEXT --es msg "文字"`（链接里的 `&` 要写成 `\&`）；熄屏会黑屏截图，`settings put system screen_off_timeout 600000`，用完改回 120000；定位需 `settings put secure location_enabled 1` 并 `pm grant … ACCESS_FINE_LOCATION`。
- 百度地图点击用 `input swipe x y x y 80`，`input tap` 不识别。
