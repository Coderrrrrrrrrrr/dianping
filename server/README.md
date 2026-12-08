# 小众点评 · 服务端

FastAPI + SQLite，为「小众点评」App 提供全部接口、AI 评分后台任务和网页管理后台。

## 本地开发

```powershell
# 在 server/ 目录下
uv venv .venv --python 3.12
uv pip install --python .venv\Scripts\python.exe -r requirements.txt
copy .env.example .env   # 按需修改（XZ_ENV=development）
.venv\Scripts\python -m pytest tests -q
.venv\Scripts\uvicorn app.main:app --reload --port 8000
```

- 接口文档（仅 development）：http://127.0.0.1:8000/api/docs
- 管理后台：http://127.0.0.1:8000/admin（账号来自 `XZ_ADMIN_USERNAME` / `XZ_ADMIN_PASSWORD`，首次启动自动创建）

## 目录

```
app/
  main.py        入口（lifespan：建表、种子数据、启动 AI worker）
  config.py      配置（环境变量前缀 XZ_，见 .env.example）
  models.py      数据模型
  schemas.py     响应结构
  security.py    Argon2 密码哈希 + JWT
  storage.py     图片校验/重编码/缩略图
  seed.py        默认品类、评分规则、管理员
  ai/            client（智谱/OpenAI 兼容）、scoring（提示词与结果归一化）、profile（店铺汇总与相似推荐）、worker（后台线程）
  routers/       auth / users / shops / reviews / me(收藏+通知) / baidu(地点检索) / app(版本检查)
  admin/         网页管理后台（Jinja2 模板 + 静态样式）
tests/           端到端冒烟测试
```

## 部署

见 `../deploy/README.md`。
