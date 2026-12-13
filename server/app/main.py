"""小众点评 API — application entry point."""
import logging
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles

from .achievements import backfill
from .ai.worker import start_worker, stop_worker
from .config import get_settings
from .db import Base, engine
from .migrate import migrate
from .routers import achievements, app as app_routes
from .routers import auth, baidu, links, me, reviews, shops, users
from .seed import seed

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")


@asynccontextmanager
async def lifespan(app: FastAPI):
    Base.metadata.create_all(engine)
    migrate(engine)
    seed()
    try:
        counts = backfill()
        if any(counts.values()):
            logging.getLogger("xz.achievements").info("backfilled achievements: %s", counts)
    except Exception:  # noqa: BLE001 - a ledger backfill problem must never keep the API down
        logging.getLogger("xz.achievements").exception("achievement backfill failed")
    start_worker()
    yield
    stop_worker()


def create_app() -> FastAPI:
    settings = get_settings()
    app = FastAPI(
        title="小众点评 API",
        version="1.0.0",
        lifespan=lifespan,
        docs_url="/api/docs" if settings.is_dev else None,
        redoc_url=None,
        openapi_url="/api/openapi.json" if settings.is_dev else None,
    )
    if settings.cors_origins:
        app.add_middleware(
            CORSMiddleware,
            allow_origins=[o.strip() for o in settings.cors_origins.split(",") if o.strip()],
            allow_credentials=True,
            allow_methods=["*"],
            allow_headers=["*"],
        )
    for r in (auth.router, users.router, shops.router, reviews.router, me.router, achievements.router, baidu.router, links.router, app_routes.router):
        app.include_router(r)
    from .admin import router as admin_router

    app.include_router(admin_router)
    # nginx serves these directly in production; mounted here as a fallback / for local dev
    app.mount("/media", StaticFiles(directory=str(Path(settings.media_root))), name="media")
    app.mount("/apks", StaticFiles(directory=str(Path(settings.apk_root))), name="apks")

    @app.get("/api/health")
    def health():
        return {"ok": True, "env": settings.env}

    return app


app = create_app()


def run() -> None:
    """Local development entry: `python -m app.main`."""
    import uvicorn

    uvicorn.run("app.main:app", host="127.0.0.1", port=8000, reload=True)


if __name__ == "__main__":
    run()
