# 小众点评 · 进度记录

> 最后更新：2026-12-18 00:25（Asia/Shanghai）
> 续接时先读本文件，再读 `docs/DESIGN.md`（设计；§10 是 v2 方案，§10.4 含客户端缓存的实现说明，§10.8 是已确认的决策，§11 是成就系统，§12 是分享链接导入）和 `docs/OPERATIONS.md`（部署/打包/真机调试）。

## 下一步（断点 5：地图性能 + 建点玩法）

1. **现状**：稳定版 `main` = **`v1.3.0(11)`**；最新版 **`v1.4.0(12)`**（客户端缓存，2026-12-14 上线，尚未并入 `main`——按惯例稳定运行一段时间后再由 Administrator 决定是否合并）。服务器与本地 `release/` 保留这两个包。
2. **AI 评分暂缓（Administrator 2026-12-13 指示）**：AI 评分不是当前重点，先略过，待后期确定 AI 的使用时机再完善。服务端 AI 管线保留不动（有分数时客户端正常显示），客户端已弱化：无分数不占位、不显示「AI 评分中」、详情页不再轮询；后续开发不要把 AI 评分当作功能依赖或验收项。
3. **断点 5 进行中：设备白名单 + 积分新规 1.5.0(13)**（2026-12-17 Administrator 新增，见下方记录；代码已完成，待部署发版验证）。之后是**断点 6：地图性能 + 建点玩法**（发版号顺延为 1.6.0），设计见 DESIGN.md §10.5 与 §10.7：
   - 地图：视野分级绘制（低缩放只画城市气泡、zoom ≥ 13 画视野内单点，上限 200）、移动停止 0.5 秒后刷新、图钉增量更新、原生聚合、底部视野内地点抽屉；有本机缓存时在客户端按视野过滤，否则按视野请求服务端；
   - 建点玩法：拖动十字准星选点；照片 EXIF 自动提取拍摄位置建点（解决果园、营地、茶厂在百度搜不到的问题）；
   - 可顺手补的缓存项：详情页与点评列表、图片缓存占用统计；
   - 验证（S8 真机 + 模拟器）→ 发版 → 双版本修剪 → 推 `dev`。
4. **再往后**：`v1.6.0` 溯源链 + 专题地图（DESIGN §10.7）。
5. **腾讯地图分享链接**：真实验证暂缓（Administrator 2026-12-14）；URI 格式已支持，拿到样本再验。

## 一句话现状

**最新版 `v1.4.0(12)`（客户端缓存）已上线，稳定版 `main` = `v1.3.0(11)`**。`https://xz.justbuy.cloud/apks/12-749de1cb4641bb811998af8060101459.apk`（朋友在旧版 App 里点「检查更新」即可升级）。四大板块、公开/私密、分色地图图钉、成就系统、分享链接导入、本机缓存与离线均已验证（S8 通用包 + 模拟器）。线上库里有 Administrator 自己和朋友们录入的真实地点（test、悦云天地购物公园、航空小区、茄子恰恰等）与账号（id 4–7），**不要清理**；账号 `emufriend` 是从未登录的旧测试号，也不要动。
**`main` = 最新版 = `v1.3.0(11)`**（成就系统 + 分享链接热修）。`https://xz.justbuy.cloud/apks/11-245b7e490fe3611b4abc6ad0c9495ec9.apk`。四大板块、公开/私密、分色地图图钉、积分 / 称号 / 徽章 / 好友榜、高德 / 百度分享链接导入均已验证（S8 通用包 + 模拟器）。线上库里有 Administrator 自己的测试数据：地点「test」「悦云天地购物公园」与几位朋友的账号（id 6、7），**不要清理**；账号 `emufriend` 是从未登录的旧测试号，也不要动。

## 2026-12-18 凌晨：断点 5 设备白名单 + 积分新规 `v1.5.0(13)`（代码完成，待部署发版验证）

- **需求与设计**（Administrator 2026-12-17 提出，七项细节逐条确认，见 DESIGN.md §13 与 §11.1）：设备白名单（首次登录即申请、管理员后台一键批准；一人一机；已登录设备升级后自动批准；换机由管理员解绑）+ 积分新规（贡献新地点 10 / 5 分、被评论每位新朋友 +5、被收藏 / 分享 +2、评论他人 +1 每地点一次；每一分可追溯、可扣回；**历史数据不补记**）。插在原断点 5（地图性能 + 建点玩法）之前，版本号顺延。
- **服务端（已提交 `d29ff58`，pytest 30 passed）**：`devices.py`（绑定 / 校验 / 全局 `/api/*` 闸门中间件，豁免：health、App 更新、登录注册刷新）、`devices` / `shop_shares` / `app_meta` 表、迁移记录 `device_migration_max_user_id`、后台「设备」页与概览待批准数、`撤销加分` 操作；积分改为按「目标值 − 流水净额」结算（`point_events.ref` 为键），启动补记停用；`XZ_DEVICE_GATE=0` 为紧急回滚开关（测试环境默认关）。
- **客户端（已写完，analyze 无新增问题，6 项单测通过）**：`core/device.dart`（安装标识存加密存储 + 机型 / Android ID）、请求头、403 设备错误 → `deviceStateProvider` → 路由强制跳 `/device`「设备待批准 / 已被解绑」页；地点页分享按钮（`share_plus`，上报 `POST /api/shops/{id}/share`）；成就页规则文案改为服务端下发；`device_info_plus` 两个新依赖；`publish-apk.ps1 -Force`。
- **剩余步骤（续接时从这里开始）**：① 部署前在服务器手动留备份 → `deploy.ps1 -SkipSetup`（闸门随部署开启，迁移记录存量账号）→ 看 `/admin/devices`；② `publish-apk.ps1 -Force` 发布已构建的 `release\xiaozhong-1.5.0-13-universal.apk`（sha256 以 `Get-FileHash` 为准）；③ 验证：模拟器临时账号走「登录 → 设备待批准页 → 后台批准 → 重新检查恢复」+ 第二台设备 / 解绑 / 他人设备；S8（emutest）升级后应**无感通过**（存量账号自动批准）、分享按钮、成就页新规则；④ 双版本修剪（稳定版 `1.3.0(11)` + 最新版 `1.5.0(13)`）、文档收尾、提交并推 `dev/2026-12-18` + tag `v1.5.0`。
- **注意**：闸门开启后旧版 App（≤ 1.4.0）会收到「请把小众点评更新到最新版本」，检查更新接口不受影响，所以务必紧接着发布强制更新；部署时服务器上 `docker logs` 应出现 `device whitelist covers accounts up to id N`。

## 2026-12-14 晚：断点 4 客户端缓存 `v1.4.0(12)`（已上线）

- **做法**：缓存做在请求层（`app/lib/core/cache.dart` + `providers.dart` 的 `_getJson`），不给每个页面各写一套。缓存对象、版本映射与流程见 DESIGN.md §10.4 的「实现说明」。纯客户端改动，服务端沿用 v1.2.0 的 `/api/sync/versions`，未部署服务端。
- **授权与管理**：首页首次弹一次「允许本机缓存？」（暂不 = 保持关闭）；「我的 → 缓存与离线」有总开关、按板块的地点数 / 占用 / 更新时间、单板块清空与一键清空（`cache_page.dart`）。存档目录按账号 `xz-cache/u<id>/`，每个键一个 JSON 文件。
- **离线**：存档先出、后台核对失败则保留并显示「当前离线 · 显示的是 N 分钟前缓存的地点」；从未缓存过的列表显示「无法连接服务器」+ 重试（原先误显示成「还没有地点」）。板块 / 类目树也进缓存，断网冷启动首页不再只剩「全部」一个按钮。
- **顺手修**：写点评页「换一处」现在带上 `group`；列表加载失败且为空时显示错误与重试而不是「还没有地点」；下拉刷新与自己写入后的 5 秒内强制走服务器。
- **踩坑（都靠「模拟器 + 服务端日志按秒对照」抓出来的）**：
  1. Riverpod 3 的 family notifier 没有 `FamilyNotifier`，改为构造函数接收参数的 `Notifier` + `NotifierProvider.family`；
  2. 冷启动瞬间设置还在从磁盘读（`value` 为 null）→ 被当成「缓存关闭」而走纯在线：改为 `await cacheSettingsProvider.future`；授权询问同理（S8 上第一次根本没弹）；
  3. 缓存目录还在初始化时 `ApiService` 拿到空的缓存服务 → 先发一轮纯在线、存储就绪后再走一轮缓存：改为 `FutureProvider<CacheService>` 且每次可缓存请求先 `await` 它；
  4. 想从服务端日志验证「零正文」时，同一公网 IP 下混着 Administrator 手机上 App 的请求，无法按 IP 区分——改为受控冷启动 + 带时间戳的 `docker logs -t` + 客户端临时诊断日志交叉确认。最终两次冷启动服务器只收到 `notifications`、`sync/versions` 与 `reviews/latest`。
- **验证**：`flutter analyze` 无新增问题；`flutter test` 6 项（版本映射、可缓存判定、键、存档读写 / 列表 / 按板块清空、损坏文件当作未命中）；模拟器（临时账号）走完授权 → 首页 / 列表 / 缓存页 → 断网冷启动 → 恢复网络重试；S8 通用包：授权弹窗、地图冷启动用缓存图钉渲染（共 4 处含 1 处城市级 🔒）、缓存页占用。无头模拟器仍渲染不了百度地图（软件 GL 缺 EGL 配置会崩，已知）。
- **发版**：`1.4.0(12)` arm64 + universal，发布包 sha256 `557916d5…` 与 S8 / 模拟器验证包一致；服务器与本地保留稳定版 `1.3.0(11)` + 最新版 `1.4.0(12)`。临时账号已按 id 精确删除，未创建测试地点。

## 2026-12-14 晚：`v1.3.0(11)` 合并至 `main`

- Administrator 确认高德、百度分享链接已通过，腾讯地图验证暂缓，并授权把当前代码存为 `main`。
- `main`：`a8caa33`（v1.2.1）→ `3c480e5` 之后的文档提交（成就系统 + 12-14 分享链接热修）。热修是纯服务端的，已安装的 `1.3.0(11)` 直接受益，没有另发安装包；tag `v1.3.0` 仍指向安装包 `11` 的源码提交 `b743055`。
- 按双版本规则：稳定版与最新版重合 → 服务器与本地 `release/` 只留 `1.3.0(11)`（`1.2.1(10)` 由 `prune-apks.py` 清理）。

## 2026-12-14 晚：分享链接导入修复（服务端热修，已上线）

- **问题**：App 里「分享链接导入」解析不出地点。用 Administrator 给的两条样本复现：
  - 高德 `https://surl.amap.com/2mDV9CV41t356`（分享文字是「航空小区 / 住宅区 / 日新路2280号 / 链接」四行）：短链 302 到 `wb.amap.com/?p=POI_ID,纬度,经度,航空小区,日新路2280号`（**信息全在这一跳**），最终落地页 `www.amap.com/ssr/place/ID` 是纯 JS 壳、查询参数已丢失；旧代码只解析最终 URL → 一直报「链接里没有地点名称」。
  - 百度 `https://j.map.baidu.com/9c/UtEK`：302 到 `map.baidu.com/?newmap=1&s=inf%26uid%3D<uid>`，uid 藏在被编码的 `s` 参数里，旧解析器不认识。
  - 排查中还发现提取链接的正则字符集**缺逗号**：腾讯 `coord:lat,lng`、百度 `location=lat,lng` 这类带裸逗号的链接会被截断（本地单测用 mock 的 history 曾掩盖这个问题，已补「实际请求的 URL 必须等于完整链接」断言）。
- **修复（`server/app/routers/links.py` 重写解析部分）**：整段分享文字按 ASCII 字符集提取链接（含裸逗号、无协议头短链）；**逐跳解析重定向链**；新增高德 `wb.amap.com/?p=`、`ditu.amap.com/regeo`、百度 `s` 参数里的 `uid` / `wd`、任意百度链接里的 `uid`、**腾讯地图** `apis.map.qq.com/uri/v1/marker` 与 `map.qq.com?pointx=&pointy=`；有坐标缺城市 / 区县时用百度逆地理编码补全；坐标统一 6 位小数。pytest **27 passed**（`test_links.py` 用真实跳转链做离线夹具）。设计见 DESIGN.md §12。
- **验证**：线上（腾讯云服务器出口）5 种形态全部 200——高德整段分享文字、链接后紧跟中文和中文标点、百度短链（解析出「茄子恰恰·新云南山野菜(万象城店)」+ 电话 + uid）、百度 marker 裸逗号链接、腾讯 marker URI；模拟器 + 已安装的 **1.3.0 App**（未升级）走完整流程：粘贴百度短链 / 高德短链 → 「添加地点」表单的名称、城市、区县、地址、经纬度、电话全部自动填好。临时账号已按 id 精确删除，没有创建任何测试地点。
- **客户端（未发版，随下一个版本发布）**：`promptShareLink` 输入框改为多行、提示「直接粘贴…整段文字或链接」；候选确认框文案改为通用；坐标按 6 位小数回填。**服务端修复对现有 1.3.0 立即生效，不需要为此发新包。**
- **还缺的样本**：腾讯地图 App 里「分享」出来的真实短链（不是 URI 格式）没有样本，尚未验证；高德「分享位置」（非地点）与百度「路线分享」只做了基础处理。遇到解析不了的链接时，把整段分享文字发给 Administrator 即可补。

## 2026-12-13 下午：成就系统 v1.3.0(11)

- **规则（Administrator 逐项确认）**：录入新地点 +10（每个地点只计一次，重复 / 合并 / 删除不计或扣回）；板块专属信息填写完整 +5（最多算 3 项，吃喝 / 实用只有 1 个字段填满即可，**敏感字段不计**）；地点首次有照片 +5；首条点评 +5。称号按板块积分三级：≥10 新手 → ≥100 **达人**（美食达人 / 玩乐达人 / 供应链达人 / 生活达人）→ ≥300 大神；昵称旁展示最高称号。徽章：🚩 开荒者（城市首店）、🎯 全能玩家（四板块都有录入）、🔥 人气地点（被 5 人加入清单）。展示：我的页成就卡 + 成就页（板块进度 / 徽章 / 规则 / 明细）+ 好友榜 + 点评评论昵称旁称号徽章 + 达成时祝贺弹窗与消息通知。后台可看积分称号并手动调整。
- **服务端**：`achievements.py`（规则 + 流水引擎 + 补记）、`point_events` 流水表、`users.points / board_points / badges`、通知表重建为 actor / review 可空并加 `text`、`/api/me/achievements`、`/api/achievements/leaderboard`、建点 / 传图 / 首评 / 收藏 / 后台删除合并与隐藏的加减分挂接、`INSERT OR IGNORE` + 按地点部分唯一索引保证幂等、启动幂等补记。pytest **19 passed**（新增 `test_v13_achievements.py`）。
- **踩坑与修复**：
  - 吃喝 / 实用板块只有 1 个专属字段，「填 ≥3 项」永远拿不到分 → 阈值改为 `min(3, 公开字段数)`；敏感字段不计入。
  - SQLite 删除行后会复用 id：被删地点的旧流水会让同 id 的新地点被幂等拦截 → 扣回时把流水与 `shop_id / review_id` 解绑（明细保留在 note 里）。
  - **客户端**：`routerProvider` 原来 `ref.watch(authControllerProvider)` 整个状态 → 任何资料刷新（现在每次加分后都会刷新）都会重建 GoRouter、导航栈被重置回首页（编辑资料后也会，属旧隐患）。改为 redirect 内 `ref.read` + 仅在登录态变化时 `refreshListenable` 通知。
  - **祝贺弹窗的时机**：go_router 用 pages 驱动导航，页面替换时会连带移除挂在该页上的命令式弹窗；根导航 context 又位于 `InheritedGoRouter` 之上（`GoRouter.of(root)` 会抛错）。最终方案：保存页只负责 `refreshAchievements(ref)` + `setPendingAward(award)` + 跳转，由**目标页**（地点页 / 写点评页）在首帧回调里 `showPendingAward(context)` 弹窗——「查看我的成就」与返回都落在正确的页面上。
  - 模拟器驱动：`input keyevent 4` 在软键盘尚未弹出时会直接 pop 页面，改用滚动 + 应用内返回键，不再发 BACK；PowerShell 里 `Type` 是内置别名（Get-Content），函数不能叫这个名字。辅助脚本固化为 `deploy/scripts/ui-helper.ps1`。
- **验证**：
  - pytest **19 passed**（新增 `test_v13_achievements.py`：计分 / 阈值 / 敏感字段不计 / 幂等 / 扣回 / 称号 / 徽章 / 好友榜 / 后台调整 / 补记 / 通知表迁移）。
  - S8（通用包，`emutest` 只读）：点评旁「吃喝新手」徽章、我的页成就卡、成就页（四板块进度 / 开荒者徽章 / 规则 / 积分明细）、好友榜 🥇 ✓。
  - 模拟器 AVD `xz35`（临时账号 `xz_v13_demo`，API 35 x86_64）：录入地点 → 写点评页弹出「获得称号…」+「获得徽章「全能玩家」」→ 查看我的成就 → 返回 → 发布首条点评 → 地点页轻提示「+5 分 · 写下首条点评 +5」→ 消息页 🏆/🏅 通知 ✓；后台删除 4 个测试地点后积分 45 → 0、流水出现 4 条「地点已删除」扣回 ✓；后台用户页显示积分 / 称号 / 各板块积分 / 徽章 ✓。
  - 测试数据已按「名称前缀 + created_by + can_edit 三重校验、账号按唯一匹配行的 id」清理；服务器恢复为 `admin / emutest / emufriend` + 地点「test」。
- **发版**：`1.3.0(11)` arm64 + universal，发布包 sha256 与模拟器 / S8 验证包一致（`aa64dc7c…`）；服务器与本地保留稳定版 `1.2.1(10)` + 最新版 `1.3.0(11)`。部署前在服务器手动留了迁移前备份 `/var/backups/xiaozhong/xz-20261213-1519-pre-v130.tgz`。

## 2026-12-13 下午：v1.2.1(10) 修复发版 + 合并 main

- **发版失误与修复**：`1.2.0(9)` 的通用包是 13:50 构建的，早于 14:11 的地图图钉修复（第三次构建只重建了 arm64），包内 **0 个图钉资源** → 通用包用户地图不显示图钉；S8 验证用的是 arm64 所以没发现。处理：用当前代码重新构建 arm64 + universal 为 **`1.2.1(10)`**，这次把 **universal** 装到 S8 验证（临时造 1 公开 + 1 私密点，紫色 🔒 / 橙色 / 绿色图钉均显示），发布后比对服务器记录的 sha256 与本地验证包一致。
- **合并 main**：`main` 快进到 `v1.2.1(10)` 并打 tag `v1.2.1`（`backup-github.ps1 -AllowMain`，Administrator 明确授权）；`0e4a9e3` 是 `v1.2.0` 源码（未打 tag，因其通用包有缺陷）。
- **双版本清理**：稳定版与最新版重合 → 服务器与本地只留 `1.2.1(10)`；`prune-apks.py` 增加「稳定版 == 最新版时允许只留一个包」的窄口径放行，其余少于 2 个的情况仍然拒绝。
- **误删账号事故与恢复（如实记录）**：清理临时账号 `xz_v121_tmp` 时，脚本用「该行之前 700 字符包含用户名」做匹配，结果把上一行的 **`emufriend`（id=5，12-09 创建、从未登录、无任何内容的模拟器测试账号）** 一并删除了。处理：从当天 03:30 备份只读核对（无点评 / 评论 / 赞 / 收藏 / 地点），线上库核对无悬空计数与孤儿地点，随后以应用同 uid 把这一行按原 id 精确恢复（先留 `/tmp` 安全副本，恢复后复核用户表为 `admin / emutest / emufriend`，其他数据未动）。**教训**：后台批量清理必须按「用户名精确匹配本行」或先列出 id → 用户名映射再逐个二次确认；优先用带唯一 id 的接口而不是解析 HTML 上下文。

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
- 节奏：~~第 0 步运维止血（已完成）~~ → ~~v1.2.1 全类目 + 隐私 + 增量同步协议（已合并 main）~~ → ~~v1.3.0 成就系统（已上线）~~ → 客户端缓存 → 地图性能 + 建点玩法 → 溯源链 + 专题地图。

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
- 地图当前仍为「全量图钉 + 首次居中」模式（数据量小于 10 时足够）；视野分级 + 增量 + 原生聚合留到客户端缓存 / 地图性能版本。
- 写点评页从首页进入时「换一处」会丢失 `group` 参数（小问题，做缓存版时顺手修）。
- 通用包验证：S8 是 arm64，`install -r` 通用包会按 arm64 运行；纯 32 位机型未实机验证。
- 高德地点页链接目前靠百度候选，用户若有高德 Web 服务 Key 可精确解析：`set-env.ps1 -Name XZ_AMAP_WEB_KEY -Value …`。
- 腾讯地图：`apis.map.qq.com/uri/v1/marker` 与带 `pointx / pointy` 的落地链接已支持（2026-12-14）；腾讯 App 分享出来的其他短链格式尚无样本，未验证。
- GitHub `main` 分支目前是 `v1.2.1`（`a8caa33`），最新代码（`v1.3.0` 成就系统）在 `dev/2026-12-13`，待用户同意后再决定是否合并进 `main`。
- 成就系统已知限制：地点「删除」并「补录」会重新按新地点计分；目前只通过「重复百度地点不计分 + 管理员删除/合并扣回」防刷，未做更复杂的风控（十来个朋友自用够用）。
- 模拟器自动化验证：AVD `xz35`（API 35 x86_64）可用于写入流程测试（不碰 S8 上登录的账号），无头启动命令 `& 'D:\AndroidSDK\emulator\emulator.exe' -avd xz35 -no-snapshot -no-boot-anim -no-audio -no-window -gpu swiftshader_indirect`，配 `deploy/scripts/ui-helper.ps1`（截图与 UI 导出落在 `deploy/.tmp/`）；注意无头模式不渲染百度地图。

## 速查

- **GitHub 备份**：`powershell -ExecutionPolicy Bypass -File deploy\scripts\backup-github.ps1 -Branch dev/<日期>`（走 Clash 代理与 `deploy/.secret/github-token.txt`）。**未经 Administrator 同意不得推送/覆盖 main**（pre-push 钩子会拒绝）。
- 发版：改 `app/pubspec.yaml` 版本 → `deploy/scripts/build-apk.ps1 -Universal` → **先确认要发布的那个包就是真机验证过的构建**（比较构建时间 / sha256；用 `[IO.Compression.ZipFile]` 查看 APK 内 `assets/flutter_assets/assets/...` 是否齐全），通用包有改动时把 universal 装到 S8 验证 → `deploy/scripts/publish-apk.ps1 -Apk release\xiaozhong-x.y.z-N-universal.apk -VersionName x.y.z -VersionCode N -Notes "..."` → `python deploy\scripts\prune-apks.py`（先 dry run）→ `--yes`；本地 `release/` 同步只留稳定版 + 最新版（重合时只留一个）。
- 后台清理测试数据：**只在脚本里删除本次自己创建、且按用户名 / 地点名精确匹配到本行的记录**，删除前打印 id → 名称映射；绝不解析 HTML 上下文片段做匹配。
- 服务器只读排查 / 精确修复：`powershell -ExecutionPolicy Bypass -File deploy\.tmp\remote-run.ps1 -Command "..."`（dot-source `ssh-common.ps1` 会被执行策略拦截，必须走 `-File`）；SQLite 是 WAL 模式（主文件仅 4 KB，数据都在 `-wal`），看库要连同 `-wal/-shm` 一起拷到 `/tmp` 再用 `docker run --rm --network none -v /tmp/xzchk:/chk xz/xiaozhong:latest python …` 只读打开；写操作用 `--user 986:978`（应用同 uid）。每日备份：`/var/backups/xiaozhong/xz-*.tgz`（含 `data/` 的 db / wal / shm / media）。
- 服务端部署：`powershell -ExecutionPolicy Bypass -File deploy\scripts\deploy.ps1 -SkipSetup`；pytest 用 `server\.venv\Scripts\python.exe -m pytest -q`（直接跑 `pytest.exe` 会找不到 `app` 模块）。
- Flutter：`powershell -ExecutionPolicy Bypass -File deploy\scripts\flutter.ps1 analyze|build ...`（`D:\flutter\flutter\bin\flutter.bat`）。
- 真机 Wi-Fi adb：插线后 `adb -s 98899a32564d445548 tcpip 5555`，读 `wlan0` IP 再 `adb connect <IP>:5555`（当前 `192.168.2.102:5555`）；启动用 `monkey -p com.xiaozhong.dianping -c android.intent.category.LAUNCHER 1`（MainActivity 不在包根目录，`am start -n` 会报错）；输入中文先 `ime set com.android.adbkeyboard/.AdbIME`，用 `am broadcast -a ADB_INPUT_TEXT --es msg "文字"`（链接里的 `&` 要写成 `\&`）；熄屏会黑屏截图，`settings put system screen_off_timeout 600000`，用完改回 120000；定位需 `settings put secure location_enabled 1` 并 `pm grant … ACCESS_FINE_LOCATION`。
- 截图：`screencap -p /sdcard/_xz_shot.png` + `adb pull`（PowerShell 重定向会损坏 PNG）。
- 百度地图点击用 `input swipe x y x y 80`，`input tap` 不识别。

