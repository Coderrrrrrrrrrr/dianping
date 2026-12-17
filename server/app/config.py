"""Application settings, read from environment variables / .env (prefix XZ_)."""
from functools import lru_cache
from pathlib import Path

from pydantic import Field
from pydantic_settings import BaseSettings, SettingsConfigDict

SERVER_ROOT = Path(__file__).resolve().parent.parent


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="XZ_", env_file=SERVER_ROOT / ".env", env_file_encoding="utf-8", extra="ignore"
    )

    env: str = "production"
    secret_key: str = "dev-secret-change-me"
    base_url: str = "http://127.0.0.1:8000"
    db_path: str = str(SERVER_ROOT / "data" / "xiaozhong.db")
    media_root: str = str(SERVER_ROOT / "data" / "media")
    apk_root: str = str(SERVER_ROOT / "data" / "apks")

    access_token_days: int = 7
    refresh_token_days: int = 180

    ai_base_url: str = "https://open.bigmodel.cn/api/paas/v4"
    ai_api_key: str = ""
    ai_model: str = "glm-4-flash"
    ai_timeout_seconds: float = 60.0
    ai_poll_seconds: float = 2.0
    ai_max_attempts: int = 5

    baidu_server_ak: str = ""
    amap_web_key: str = ""  # optional: exact Amap place-page link resolution (restapi.amap.com)
    device_gate: bool = True  # v1.5: only approved, account-bound devices may call the API (emergency off switch)

    admin_username: str = "admin"
    admin_password: str = "change-me-too"

    max_image_mb: int = 10
    max_apk_mb: int = 200

    cors_origins: str = ""  # comma separated, only needed for a web client

    @property
    def is_dev(self) -> bool:
        return self.env == "development"


@lru_cache
def get_settings() -> Settings:
    s = Settings()
    for p in (Path(s.db_path).parent, Path(s.media_root), Path(s.apk_root)):
        p.mkdir(parents=True, exist_ok=True)
    return s
