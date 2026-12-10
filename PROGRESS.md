# 小众点评 · 进度记录

> 最后更新：2026-12-10 21:00（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/OPERATIONS.md`（部署/打包/真机调试）和 `docs/DESIGN.md`（设计）。

## 一句话现状

**项目完成并经真机验证**：服务端（腾讯云 Docker + HTTPS）、管理后台、AI 打分（智谱 glm-4-flash）、百度地点检索、百度地图（真机出图）、App 内更新全部跑通；最新版 **1.0.4(5)** 通用包已发布；三星 Galaxy S8（Android 8.0）上验证了登录、首页、店铺详情（AI 分数/维度/标签/人均/小地图）、全屏地图、想去、消息、我的。

## 真机（S8）验证记录（2026-12-10 晚）

- 登录 → 首页：AI 4.5 分、标签「星巴克」「适合工作」✓
- 地图页：百度地图全屏出图、店铺星标、比例尺 ✓（拖动正常）
- 店铺详情：AI 总分/四维度条/标签/人均 ¥45（AI 提取）/导航/小地图（三里屯太古里）✓
- 从地图页点搜索 → 列表页正常（原生地图不再盖住上层页面）✓
- **已知小问题**：adb 模拟点击地图标记不弹出店铺卡片（地图拖动与空白点击都正常，怀疑百度 SDK 对合成点击的识别问题）——**请用手指点一下标记验证**；若手指也不弹，下一步改为在地图页底部直接放店铺列表条。
- 未在真机上点过的：赞/评论按钮、拍照上传、写点评（模拟器上全流程通过，API 真实 AI 打分通过）。

## 本轮修复

- 地图只显示顶部一条：`MapTab` 的 `Stack` 改为 `StackFit.expand`（原先收缩成搜索胶囊那一行 89dp）；搜索胶囊改用 `Positioned` 固定在顶部（否则被居中到屏幕中间挡住标记）。
- 从地图页跳转后原生地图浮在新页面之上：go_router 壳内压栈会保留底层页，改为 `ModalRoute.isCurrent` 为 false 时不渲染地图。
- `SizedBaiduMap`：首帧后再创建原生视图并显式给尺寸（保留 TextureMapView 默认模式；SurfaceMapView 模式在 S8 上触摸完全无效，不要开）。
- 1.0.3 → 1.0.4 发版。

## 真机 Wi-Fi 调试速查（S8: 192.168.2.106:5555）

1. 插 USB 后立刻 `adb -s 98899a32564d445548 tcpip 5555`，然后 `adb connect 192.168.2.106:5555`（手机重启或换 Wi-Fi 后 IP 会变，`deploy/scripts/find-phone.ps1` 可扫网段；若 tcpip 模式被重启清掉需再插一次线）。
2. 手机默认输入法是搜狗拼音，adb 输英文会被转成汉字：切到手机上已装的 **ADB Keyboard**（`adb shell ime set com.android.adbkeyboard/.AdbIME`），再用 `adb shell am broadcast -a ADB_INPUT_TEXT --es msg "任意中文"` 输入；测完切回搜狗。
3. 熄屏后截图全黑：`settings put system screen_off_timeout 600000`，测完改回 120000；点亮 `input keyevent 224`。
4. 百度地图用 `input tap` 识别不到点击，用 `input swipe x y x y 80`。
5. 通用驱动脚本：`deploy/scripts/emu-seq.ps1 -Serial 192.168.2.106:5555 -Steps "launch;tap:x,y;wait:3;shot:name"`。

## 发版速查

1. 改 `app/pubspec.yaml` 版本 → 2. `deploy/scripts/build-apk.ps1 -Universal` → 3. `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."` → 4. 装到 S8：`deploy/scripts/emu.ps1 -Install release\xiaozhong-x.y.z-N-arm64.apk -Serial 192.168.2.106:5555`。

## 后续可选优化

- 地图标记点击弹卡片（见上）；地图页底部加店铺列表条更实用。
- 真机拍照写点评、点赞评论的消息通知实测。
- 用户手册可按朋友反馈补充；百度地图 AK 配额默认足够（个人开发者每日配额）。
