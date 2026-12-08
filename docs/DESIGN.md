# 小众点评 · 设计文档

> 版本：v1（2026-12-08 确认）  ·  状态：已确认，实施中
> 本文件是项目的唯一事实来源，任何改动先改这里再改代码。

## 1. 产品定义

**小众点评** 是一个朋友圈子使用的店铺点评 App（Android，APK 分享安装）。不限品类和地区，店铺由用户自行添加。

与大众点评的核心差异：

| | 大众点评 | 小众点评 |
|---|---|---|
| 谁打分 | 用户手动打星 | **用户不打分**，只写文字、发图片；**AI（智谱 GLM）按管理员定义的维度自动打分** |
| 评分规则 | 固定 | **管理员在后台随时修改评分规则，并可一键重新打分** |
| 推荐 | 商业化推荐 | **AI 推荐「同地区、口味相似」的店铺，并引导加入想去清单** |
| 用户 | 公众 | 开放注册，**注册必须填真实姓名**；真实姓名/手机/微信仅管理员可见 |

## 2. 用户与权限

- 注册字段：用户名（唯一）、密码、**真实姓名（必填，仅管理员可见）**、头像（可选，默认取昵称首字生成）；手机号、微信号选填，仅管理员可见。
- 登录：用户名 + 密码 → JWT（访问令牌 7 天，刷新令牌 180 天）。
- 角色：普通用户 / 管理员（`users.is_admin`）。管理员使用独立的网页后台 `/admin/`，在 App 内没有任何管理入口。
- 封禁：管理员可封禁用户（`is_banned`），封禁后无法登录，已有令牌立即失效。

## 3. 功能清单（第一版）

### 3.1 App 页面

| 页面 | 内容 |
|---|---|
| 登录 / 注册 | 用户名、密码、真实姓名（必填）、头像；手机/微信选填 |
| 首页 | 搜索框、品类快捷筛选、热门榜（Top 10）、最新点评、"写点评"按钮 |
| 地图 | 百度地图标记所有店铺；点标记弹出店铺卡片（AI 分、地址、点评数）→ 进详情 |
| 店铺详情 | 图片轮播、AI 总分 + 维度分、地址 + 小地图 + 「导航」、加入想去 / 标记去过、点评列表（点赞、评论、每条点评的 AI 分）、**相似推荐（同地区口味相似）+ 一键加入想去** |
| 写点评 | 选店铺（搜索已有 / 新建：百度地点检索自动带出名称、地址、坐标）→ 文字 → 最多 9 张图 → 人均（选填）→ 发布；几秒后显示 AI 分 |
| 想去 / 去过 | 两个清单，可互相切换、移除 |
| 消息 | 谁赞了我的点评、谁评论了我；App 在前台时定时刷新 |
| 我的 | 头像/昵称、我的点评、想去/去过入口、修改资料、修改密码、检查更新、退出登录 |

### 3.2 网页管理后台（`/admin/`，仅管理员）

仪表盘（统计、AI 任务失败重试）· 用户管理（查看真实姓名/手机/微信、封禁、重置密码、删除）· 店铺管理（编辑、隐藏、删除、合并重复店铺）· 点评管理（查看 AI 结果、人工改分、隐藏/删除、重新打分）· 品类与维度管理 · **评分规则编辑 + 一键重新打分** · AI 模型设置 · **APK 版本发布（上传即推送 App 内更新）**

### 3.3 分发与更新

- APK 通过朋友间分享安装（需允许"安装未知来源应用"）。
- App 启动时请求 `GET /api/app/latest`，有新版本则弹窗展示更新说明 → 下载 APK（显示进度）→ 调用系统安装器。
- 签名证书：`app/android/keystore/xiaozhong-release.jks`，**备份在 `release/keystore-backup/`，务必另行妥善保管**。证书丢失 = 无法覆盖安装升级。

## 4. AI 评分与推荐设计

### 4.1 维度（默认，可按品类在后台配置）

- 美食 / 饮品 / 咖啡等餐饮类：**口味、环境、服务、性价比**
- 其他品类：**服务、环境、性价比**
- 每条点评：各维度 1.0–5.0（一位小数），文中未提及的维度为 `null`；总分 1.0–5.0。

### 4.2 流程

1. 用户发布点评 → 立即入库并返回（`ai_status = pending`），写入 `ai_jobs` 队列。
2. 后台任务调用智谱 GLM（JSON 模式），输入：品类、维度列表、店名、点评文字、人选填的人均；输出：`total`、`dims`、`tags`（口味/风格标签，用于推荐）、`price_per_person`（人未填时提取）。
3. 成功 → 更新点评并重新汇总店铺分：`店铺总分 = 所有有效点评 AI 总分的平均值`，`维度分 = 各维度非空值的平均值`；`profile_tags` = 所有点评标签按出现频次排序的前 N 个。
4. 失败 → 指数退避重试（最多 5 次），后台可手动重试；管理员可人工改分（`ai_overridden`，重打分不覆盖人工分）。

### 4.3 评分规则（提示词模板）

管理员可在后台编辑，模板变量：`{category}` `{dimensions}` `{shop_name}` `{review_text}` `{price_per_person}`。默认规则强调：以文字中体现的真实体验为依据；纯陈述无评价倾向给中性分；明显广告/灌水给低分并打 `广告嫌疑` 标签。

### 4.4 相似推荐

候选 = 未隐藏、3 km 内、有 AI 标签的店铺；相似度 = 标签 Jaccard × 0.7 + 归一化 AI 总分 × 0.3 + 同品类加成；取前 5。无标签时退化为「同品类附近按分排序」。结果带「加入想去」按钮。

### 4.5 榜单

- 热门榜：`热度 = 店铺 AI 总分 × log2(2 + 点评数) + 近 30 天新点评数 × 0.2`，按品类可筛选。

## 5. 技术架构

```
Flutter App ──HTTPS──▶ Nginx(xz.justbuy.cloud) ──▶ FastAPI 127.0.0.1:8000 ──▶ SQLite(WAL) + /var/lib/xiaozhong/media
                              │ 静态: /media/*(图片) /apks/*(安装包)          ├─ 后台 AI 任务(智谱 GLM)
                              └─ 现有站点不受影响: linghua(:3000) cm3-battle(:8787)  └─ 管理后台(Jinja2)
```

- **客户端**：Flutter 3.47 / Dart 3.13，Material 3，Riverpod 状态管理，dio 网络，go_router 路由，百度官方 Flutter 地图插件；`applicationId = com.xiaozhong.dianping`；minSdk 24。
- **服务端**：Python 3.11，FastAPI + Uvicorn，SQLAlchemy 2 + Alembic，SQLite（WAL），Pillow（图片校验、去 EXIF、缩略图），httpx（智谱 / 百度），pwdlib[argon2] + PyJWT。
- **AI**：智谱 `https://open.bigmodel.cn/api/paas/v4/chat/completions`，模型与地址在后台可改，API Key 只放在服务器 `.env`。
- **百度地图**：App 内地图用 Android 端 AK（绑定包名 + 签名 SHA1）；服务器地点检索用服务端 AK。
- **部署**：systemd 服务 `xiaozhong.service`，Nginx 反代 + Let's Encrypt（certbot --nginx）。服务器：Alibaba Cloud Linux 4，2 核 3.5G，47.109.27.231。

## 6. 数据模型（概要）

users · categories(name, dims) · shops(name, category, address, city, district, lat, lng, baidu_uid, ai_score, ai_dims, profile_tags, review_count, status) · shop_photos · reviews(content, price_per_person, ai_score, ai_dims, ai_tags, ai_status, ai_overridden, like_count, comment_count, status) · review_photos · review_likes · review_comments · favorites(kind: want|been) · notifications · ai_jobs(kind, target_id, status, attempts) · app_versions(version_name, version_code, apk_path, sha256, notes, is_latest, is_force) · refresh_tokens · ai_settings(rubric, model, base_url)

## 7. 安全与运维

- HTTPS 强制；JWT 密钥、智谱 Key、百度 AK 均在服务器 `/opt/xiaozhong/.env`（权限 600）。
- 上传：仅图片（Pillow 校验），单张 ≤ 10 MB，服务端重编码并生成缩略图；APK 仅管理员可上传。
- 备份：每日 `xz-backup.timer` 打包 `db + media + .env` 到 `/var/backups/xiaozhong/`，保留 14 天。
- 日志：`docker logs xiaozhong`。
- 部署方式：本机 `deploy/scripts/` 通过 SSH（plink/pscp）上传并执行。

## 8. 实际部署（2026-12-09）

- **服务器**：腾讯云 106.54.232.48（CentOS 7 + 宝塔）。域名备案在腾讯云，阿里云那台因未接入备案被拦截，已改用腾讯云。
- 运行方式：Docker（`python:3.11-slim`，宿主机自带 Python 缺 ssl 模块），容器 `xiaozhong` 监听 127.0.0.1:8010，宝塔 nginx 反代 + Let's Encrypt（`xz.justbuy.cloud`，自动续期 cron）。
- 客户端构建：Flutter 3.47.2 / AGP 9.1 / Gradle 9.3.1 / JDK 25；百度地图插件 `flutter_baidu_mapapi_map 4.0.3`；签名证书 SHA1 `C4:81:34:AE:…:DC:46`。
- 首个版本 1.0.0(1) 已发布：`https://xz.justbuy.cloud/apks/1-33804ecffba1e14ac3de97047f1716ae.apk`。

## 9. 待用户完成

- [x] DNS `xz.justbuy.cloud → 106.54.232.48`，HTTPS 已签发
- [ ] 百度地图 **Android 端** AK（包名 `com.xiaozhong.dianping`，SHA1 见 `release/keystore-backup/README.txt`）→ 填入 `app/android/baidu.properties` 后重新打包
- [ ] 百度地图 **服务端** AK → `deploy/scripts/set-env.ps1 -Name XZ_BAIDU_SERVER_AK`
- [ ] 智谱 API Key → `deploy/scripts/set-env.ps1 -Name XZ_AI_API_KEY`
- [ ] 三星 S8 换数据线后重新连接，真机验证
