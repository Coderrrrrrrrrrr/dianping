"""Image storage: validate, re-encode (strip EXIF), resize, thumbnails."""
import io
import uuid
from datetime import datetime, timezone
from pathlib import Path

from PIL import Image, ImageOps

from .config import get_settings

Image.MAX_IMAGE_PIXELS = 60_000_000

ALLOWED_TYPES = {"image/jpeg", "image/png", "image/webp"}
MAX_SIDE = 2048
THUMB_SIDE = 480
JPEG_QUALITY = 85


class ImageError(ValueError):
    pass


def _media_root() -> Path:
    return Path(get_settings().media_root)


def _process(img: Image.Image, max_side: int) -> Image.Image:
    img = ImageOps.exif_transpose(img)
    if img.mode not in ("RGB", "L"):
        img = img.convert("RGBA")
        bg = Image.new("RGB", img.size, (255, 255, 255))
        bg.paste(img, mask=img.split()[-1] if img.mode == "RGBA" else None)
        img = bg
    w, h = img.size
    if max(w, h) > max_side:
        scale = max_side / max(w, h)
        img = img.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.LANCZOS)
    return img


def save_image(data: bytes, subdir: str, content_type: str | None = None) -> dict:
    """Saves an uploaded image. Returns {'path': url_path, 'thumb': url_path, 'width', 'height'}."""
    settings = get_settings()
    if len(data) > settings.max_image_mb * 1024 * 1024:
        raise ImageError(f"图片不能超过 {settings.max_image_mb}MB")
    try:
        img = Image.open(io.BytesIO(data))
        img.load()
    except Exception as e:  # noqa: BLE001
        raise ImageError("无法识别的图片文件") from e
    if content_type and content_type not in ALLOWED_TYPES and img.format not in ("JPEG", "PNG", "WEBP"):
        raise ImageError("只支持 JPG / PNG / WebP 图片")

    now = datetime.now(timezone.utc)
    rel_dir = Path(subdir) / f"{now.year:04d}" / f"{now.month:02d}"
    target_dir = _media_root() / rel_dir
    target_dir.mkdir(parents=True, exist_ok=True)

    name = uuid.uuid4().hex
    main = _process(img, MAX_SIDE)
    thumb = _process(img, THUMB_SIDE)
    main_path = target_dir / f"{name}.jpg"
    thumb_path = target_dir / f"{name}_t.jpg"
    main.save(main_path, "JPEG", quality=JPEG_QUALITY, optimize=True, progressive=True)
    thumb.save(thumb_path, "JPEG", quality=80, optimize=True, progressive=True)

    return {
        "path": f"/media/{rel_dir.as_posix()}/{name}.jpg",
        "thumb": f"/media/{rel_dir.as_posix()}/{name}_t.jpg",
        "width": main.width,
        "height": main.height,
    }


def delete_media(url_path: str | None) -> None:
    """Best-effort removal of a stored file (and its thumbnail) by its /media/... url path."""
    if not url_path or not url_path.startswith("/media/"):
        return
    rel = url_path[len("/media/"):]
    for p in (_media_root() / rel, (_media_root() / rel).with_name(Path(rel).stem + "_t.jpg")):
        try:
            p.unlink(missing_ok=True)
        except OSError:
            pass
