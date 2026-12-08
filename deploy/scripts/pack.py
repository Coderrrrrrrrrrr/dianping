"""Pack the server code into deploy/.tmp/xz-server.tgz (cross-platform, with excludes)."""
import os
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SRC = ROOT / "server"
OUT = ROOT / "deploy" / ".tmp" / "xz-server.tgz"
INCLUDE = ["app", "requirements.txt", "tests", "Dockerfile"]
EXCLUDE_DIRS = {"__pycache__", ".venv", "data", ".pytest_cache", ".mypy_cache", ".ruff_cache"}
EXCLUDE_FILES = {".env"}


def main() -> int:
    OUT.parent.mkdir(parents=True, exist_ok=True)
    if OUT.exists():
        OUT.unlink()
    count = 0
    with tarfile.open(OUT, "w:gz") as tar:
        for inc in INCLUDE:
            p = SRC / inc
            if not p.exists():
                print(f"WARN: {p} missing", file=sys.stderr)
                continue
            if p.is_file():
                tar.add(p, arcname=inc)
                count += 1
                continue
            for dirpath, dirnames, filenames in os.walk(p):
                dirnames[:] = [d for d in dirnames if d not in EXCLUDE_DIRS]
                for f in filenames:
                    if f in EXCLUDE_FILES or f.endswith((".pyc", ".pyo")):
                        continue
                    full = Path(dirpath) / f
                    arc = full.relative_to(SRC).as_posix()
                    tar.add(full, arcname=arc)
                    count += 1
    print(f"packed {count} files -> {OUT} ({OUT.stat().st_size // 1024} KB)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
