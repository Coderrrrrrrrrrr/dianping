"""Thin client for an OpenAI-compatible chat endpoint (Zhipu GLM by default)."""
import json
import re

import httpx


class AIError(RuntimeError):
    pass


def parse_json(text: str) -> dict:
    """Tolerant JSON extraction: strips code fences, falls back to the outermost {...}."""
    text = (text or "").strip()
    fence = re.match(r"^```(?:json)?\s*(.*?)\s*```$", text, re.S)
    if fence:
        text = fence.group(1)
    try:
        data = json.loads(text)
    except json.JSONDecodeError:
        m = re.search(r"\{.*\}", text, re.S)
        if not m:
            raise AIError(f"模型没有返回 JSON：{text[:120]}") from None
        data = json.loads(m.group(0))
    if not isinstance(data, dict):
        raise AIError("模型返回的 JSON 不是对象")
    return data


def chat_json(
    *,
    base_url: str,
    api_key: str,
    model: str,
    system: str,
    user: str,
    temperature: float = 0.2,
    timeout: float = 60.0,
) -> dict:
    if not api_key:
        raise AIError("未配置 AI API Key")
    url = base_url.rstrip("/") + "/chat/completions"
    payload = {
        "model": model,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
        "temperature": temperature,
        "response_format": {"type": "json_object"},
    }
    try:
        r = httpx.post(
            url,
            headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
            json=payload,
            timeout=timeout,
        )
    except httpx.HTTPError as e:
        raise AIError(f"请求 AI 服务失败：{e.__class__.__name__}") from e
    if r.status_code != 200:
        raise AIError(f"AI 服务返回 HTTP {r.status_code}：{r.text[:200]}")
    try:
        data = r.json()
        content = data["choices"][0]["message"]["content"]
        model_used = data.get("model", model)
    except (ValueError, KeyError, IndexError, TypeError) as e:
        raise AIError("AI 服务返回格式异常") from e
    return {"result": parse_json(content), "model": model_used}
