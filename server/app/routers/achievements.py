"""Achievements: the current user's points / titles / badges, and the friends leaderboard."""
from fastapi import APIRouter
from sqlalchemy import func

from ..achievements import leaderboard, players_count, summary
from ..deps import CurrentUser, DbSession
from ..models import Shop, User
from ..schemas import user_public

router = APIRouter(prefix="/api", tags=["achievements"])


def _places_of(db, user_id: int) -> int:
    return (
        db.query(func.count(Shop.id))
        .filter(Shop.created_by == user_id, Shop.status == "active", Shop.merged_into_id.is_(None))
        .scalar()
        or 0
    )


@router.get("/me/achievements")
def my_achievements(user: CurrentUser, db: DbSession):
    """Points, highest title, per-board progress, badges, rules and the latest ledger lines."""
    return summary(db, user)


@router.get("/achievements/leaderboard")
def friends_leaderboard(user: CurrentUser, db: DbSession, limit: int = 20):
    """Active users with points, best first (nicknames, titles, points and places only)."""
    items = [
        {"rank": i + 1, **user_public(u), "places": places, "is_me": u.id == user.id}
        for i, (u, places) in enumerate(leaderboard(db, limit))
    ]
    ahead = db.query(func.count(User.id)).filter(User.is_banned.is_(False), User.points > (user.points or 0)).scalar() or 0
    return {
        "items": items,
        "total_players": players_count(db),
        "me": {**user_public(user), "places": _places_of(db, user.id), "rank": (ahead + 1) if (user.points or 0) > 0 else None},
        "rules": summary(db, user)["rules"],
    }
