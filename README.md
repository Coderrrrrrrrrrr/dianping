# 小众点评（XiaoZhong DianPing）

朋友圈子用的店铺点评 Android App：用户只写文字和图片，**AI（智谱 GLM）按管理员定义的维度自动打分**；百度地图、想去/去过、相似店铺推荐、应用内更新；FastAPI 服务端 + 网页管理后台。

| 文档 | 说明 |
|---|---|
| [docs/DESIGN.md](docs/DESIGN.md) | 产品与技术设计（已确认） |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | 部署、打包、发版、Key 配置、运维 |
| [docs/USER_GUIDE.md](docs/USER_GUIDE.md) | 给朋友们的使用说明 |

```
app/      Flutter 客户端        server/   FastAPI 服务端 + 管理后台
deploy/   构建/部署脚本         docs/     文档          release/  APK 与证书备份
```

快速上手见 [docs/OPERATIONS.md](docs/OPERATIONS.md)。

## 代码备份（GitHub）

- 远端：`https://github.com/Coderrrrrrrrrrr/dianping.git`（remote 名 `github`，令牌只存在本机 `deploy/.secret/github-token.txt`，不在仓库里）。
- **规则（2026-12-12 起）：未经项目所有者明确同意，不得推送或覆盖远端 `main`。** 日常备份一律推到新分支（如 `git push github HEAD:dev/2026-12-12`），由所有者决定是否合并。
- 本机已安装 `.git/hooks/pre-push` 钩子强制执行该规则：对 `main` 的推送会被直接拒绝，只有所有者同意后设置 `XZ_ALLOW_MAIN_PUSH=1` 才能通过。
