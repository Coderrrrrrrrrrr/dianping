"""Review scoring: builds the prompt from the admin-editable rubric and normalizes the model output."""
from __future__ import annotations

DEFAULT_RUBRIC = """你是「小众点评」的评分助手。请根据用户写的探店点评，为这家店铺打分。
店铺名称：{shop_name}
店铺品类：{category}
评分维度：{dimensions}
用户填写的人均：{price_per_person}

评分要求：
1. 各维度分值 1.0～5.0（保留一位小数），总分 1.0～5.0；点评中没有提到的维度填 null。
2. 只依据文字中体现的真实体验打分：明确赞美给 4.0 以上，明确抱怨给 2.5 以下，纯陈述、没有倾向给 3.0 左右。
3. tags：从文字里提炼 2～6 个描述口味、风格或适合场景的短标签，每个 2～6 个字，例如"麻辣""适合约会""排队久""性价比高""安静"。
4. 如果用户没有填人均，而文字里提到了价格或人均，提取为数字写入 price_per_person，否则为 null。
5. 如果点评明显是广告、灌水，或与店铺无关，flags 里加入"广告嫌疑"，并把总分压到 2.0 以下。

点评内容：
{review_text}

只输出 JSON，格式：{{"total": 4.5, "dims": {{"维度名": 4.5}}, "tags": ["..."], "price_per_person": 88, "flags": []}}"""

SYSTEM_PROMPT = "你是一个严谨的评分助手。只输出合法的 JSON 对象，不要输出任何多余的文字。"


def build_prompt(
    rubric: str,
    *,
    category: str,
    dims: list[str],
    shop_name: str,
    review_text: str,
    price_per_person: float | None,
    group_name: str = "",
    ai_hint: str = "",
    price_label: str = "人均",
) -> str:
    cat_label = f"{group_name} / {category}" if (group_name and category) else (category or group_name or "未分类")
    text = rubric.format(
        shop_name=shop_name or "（未知）",
        category=cat_label,
        dimensions="、".join(dims) if dims else "综合",
        price_per_person=f"{price_per_person:g} 元" if price_per_person else "未填写",
        review_text=review_text.strip() or "（无文字，仅图片）",
    )
    notes: list[str] = []
    if ai_hint:
        notes.append(f"品类评分补充指引：{ai_hint.strip()}")
    if price_label and price_label != "人均":
        notes.append(f"说明：本品类中的价格字段表示「{price_label}」，若文中提到对应价格请提取到 price_per_person。")
    if notes:
        text = text + "\n\n" + "\n".join(notes)
    return text


def _clamp(v, lo=1.0, hi=5.0) -> float | None:
    try:
        f = float(v)
    except (TypeError, ValueError):
        return None
    if f != f:  # NaN
        return None
    return round(max(lo, min(hi, f)), 1)


def normalize_result(data: dict, dims: list[str]) -> dict:
    total = _clamp(data.get("total"))
    raw_dims = data.get("dims") if isinstance(data.get("dims"), dict) else {}
    out_dims: dict[str, float | None] = {}
    for d in dims:
        out_dims[d] = _clamp(raw_dims.get(d))
    scored = [v for v in out_dims.values() if v is not None]
    if total is None and scored:
        total = round(sum(scored) / len(scored), 1)
    if total is None:
        raise ValueError("模型没有给出总分")

    tags: list[str] = []
    for t in data.get("tags") or []:
        if isinstance(t, str):
            t = t.strip()[:12]
            if t and t not in tags:
                tags.append(t)
        if len(tags) >= 8:
            break

    price = data.get("price_per_person")
    try:
        price = round(float(price)) if price is not None and float(price) > 0 else None
    except (TypeError, ValueError):
        price = None

    flags = [str(f)[:20] for f in (data.get("flags") or []) if f][:5]
    return {"total": total, "dims": out_dims, "tags": tags, "price_per_person": price, "flags": flags}


def score_review(
    *,
    api_key: str,
    base_url: str,
    model: str,
    temperature: float,
    timeout: float,
    rubric: str,
    category: str,
    dims: list[str],
    shop_name: str,
    review_text: str,
    price_per_person: float | None,
    group_name: str = "",
    ai_hint: str = "",
    price_label: str = "人均",
) -> dict:
    from .client import chat_json

    prompt = build_prompt(
        rubric,
        category=category,
        dims=dims,
        shop_name=shop_name,
        review_text=review_text,
        price_per_person=price_per_person,
        group_name=group_name,
        ai_hint=ai_hint,
        price_label=price_label,
    )
    resp = chat_json(
        base_url=base_url,
        api_key=api_key,
        model=model,
        system=SYSTEM_PROMPT,
        user=prompt,
        temperature=temperature,
        timeout=timeout,
    )
    return {"score": normalize_result(resp["result"], dims), "raw": resp["result"], "model": resp["model"]}
