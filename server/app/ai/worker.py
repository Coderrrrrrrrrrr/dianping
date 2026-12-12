"""Background worker: processes ai_jobs sequentially (one at a time is plenty for a friends-scale app)."""
from __future__ import annotations

import logging
import threading
from datetime import datetime, timedelta, timezone

from ..config import get_settings
from ..db import session_scope
from ..groups import group_of
from ..models import AIJob, AISettings, Review, Shop
from .profile import recompute_shop
from .scoring import score_review

log = logging.getLogger("xz.ai.worker")


class AIWorker(threading.Thread):
    def __init__(self) -> None:
        super().__init__(name="xz-ai-worker", daemon=True)
        self._stop = threading.Event()
        self._wake = threading.Event()

    def stop(self) -> None:
        self._stop.set()
        self._wake.set()

    def wake(self) -> None:
        self._wake.set()

    def run(self) -> None:
        s = get_settings()
        self._reset_stuck()
        log.info("AI worker started")
        while not self._stop.is_set():
            try:
                processed = self._process_one()
            except Exception:  # noqa: BLE001
                log.exception("AI worker iteration failed")
                processed = False
            if processed:
                continue
            self._wake.wait(timeout=s.ai_poll_seconds)
            self._wake.clear()
        log.info("AI worker stopped")

    def _reset_stuck(self) -> None:
        with session_scope() as db:
            n = db.query(AIJob).filter(AIJob.status == "processing").update({"status": "pending"})
            if n:
                log.warning("reset %d stuck AI jobs to pending", n)

    def _process_one(self) -> bool:
        now = datetime.now(timezone.utc)
        with session_scope() as db:
            job = (
                db.query(AIJob)
                .filter(AIJob.status == "pending", (AIJob.next_run_at.is_(None)) | (AIJob.next_run_at <= now))
                .order_by(AIJob.id)
                .first()
            )
            if job is None:
                return False
            job.status = "processing"
        try:
            self._handle(job.id, job.kind, job.target_id)
            with session_scope() as db:
                j = db.get(AIJob, job.id)
                j.status = "done"
                j.error = None
                j.updated_at = now
        except Exception as e:  # noqa: BLE001
            s = get_settings()
            with session_scope() as db:
                j = db.get(AIJob, job.id)
                j.attempts += 1
                j.error = str(e)[:1000]
                j.updated_at = now
                if j.attempts >= s.ai_max_attempts:
                    j.status = "failed"
                    if j.kind == "score_review":
                        r = db.get(Review, j.target_id)
                        if r:
                            r.ai_status = "failed"
                            r.ai_error = j.error
                else:
                    j.status = "pending"
                    j.next_run_at = now + timedelta(seconds=30 * (2 ** (j.attempts - 1)))
            log.warning("AI job %s (%s #%s) failed: %s", job.id, job.kind, job.target_id, e)
        return True

    def _handle(self, job_id: int, kind: str, target_id: int) -> None:
        if kind == "profile_shop":
            with session_scope() as db:
                recompute_shop(db, target_id)
            return
        if kind != "score_review":
            raise ValueError(f"unknown job kind {kind}")
        s = get_settings()
        with session_scope() as db:
            review = db.get(Review, target_id)
            if review is None or review.status == "deleted":
                return
            shop = db.get(Shop, review.shop_id)
            ai_settings = db.get(AISettings, 1)
            cat = shop.category if shop else None
            grp = group_of(cat)
            dims = list(cat.dims or grp["dims"]) if cat else list(grp["dims"])
            hint = (cat.ai_hint if cat and cat.ai_hint else "") or grp["ai_hint"]
            out = score_review(
                api_key=s.ai_api_key,
                base_url=ai_settings.base_url if ai_settings else s.ai_base_url,
                model=ai_settings.model if ai_settings else s.ai_model,
                temperature=ai_settings.temperature if ai_settings else 0.2,
                timeout=s.ai_timeout_seconds,
                rubric=ai_settings.rubric if ai_settings else "",
                category=cat.name if cat else "",
                dims=dims,
                shop_name=shop.name if shop else "",
                review_text=review.content,
                price_per_person=review.price_per_person,
                group_name=grp["name"],
                ai_hint=hint,
                price_label=grp["price_label"],
            )
            review.ai_raw = out["raw"]
            review.ai_model = out["model"]
            if not review.ai_overridden:
                sc = out["score"]
                review.ai_score = sc["total"]
                review.ai_dims = sc["dims"]
                review.ai_tags = sc["tags"]
                review.ai_flags = sc["flags"]
                if review.price_per_person is None:
                    review.price_per_person = sc["price_per_person"]
                    review.ai_price = sc["price_per_person"]
            review.ai_status = "done"
            review.ai_error = None
            shop_id = review.shop_id
        with session_scope() as db:
            recompute_shop(db, shop_id)


_worker: AIWorker | None = None


def start_worker() -> AIWorker:
    global _worker
    if _worker is None or not _worker.is_alive():
        _worker = AIWorker()
        _worker.start()
    return _worker


def stop_worker() -> None:
    global _worker
    if _worker:
        _worker.stop()
        _worker = None


def wake() -> None:
    if _worker:
        _worker.wake()


def enqueue(db, kind: str, target_id: int) -> AIJob:
    """Create a job (deduplicating pending ones for the same target) and wake the worker."""
    existing = (
        db.query(AIJob)
        .filter(AIJob.kind == kind, AIJob.target_id == target_id, AIJob.status.in_(["pending", "processing"]))
        .first()
    )
    if existing:
        return existing
    job = AIJob(kind=kind, target_id=target_id, status="pending")
    db.add(job)
    db.flush()
    wake()
    return job
