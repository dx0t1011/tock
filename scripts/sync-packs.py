#!/usr/bin/env python3
"""Собирает один звуковой каталог для обеих платформ.

Берёт паки macOS из macos/Resources/Packs (по записи на клавишу) и раскладывает
их в packs/ в формате Tock-манифеста, который читает нативное приложение на
Rust для macOS и Windows. Один каталог — обе платформы, без дублей аудио.

Запуск: python3 scripts/sync-packs.py
"""
from __future__ import annotations

import hashlib
import json
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MACOS_PACKS = ROOT / "macos" / "Resources" / "Packs"
TARGET = ROOT / "packs"

MODIFIERS = (
    "shift", "control", "alt", "meta", "cmd", "command", "caps", "tab",
    "escape", "fn", "option", "win", "super", "os",
)
NAMED = {
    "Space": "space", "space": "space", "57": "space",
    "Enter": "enter", "enter": "enter", "28": "enter",
    "Backspace": "backspace", "backspace": "backspace", "14": "backspace",
}


def category(code: str) -> str:
    if code in NAMED:
        return NAMED[code]
    low = code.lower()
    if any(low.startswith(prefix) for prefix in MODIFIERS):
        return "modifier"
    if low.startswith("f") and low[1:].isdigit() and 1 <= int(low[1:]) <= 24:
        return "function"
    return "regular"


def slug(text: str) -> str:
    cleaned = "".join(ch if ch.isalnum() else "-" for ch in text.lower())
    return "".join(part for part in cleaned.split("-") if part)


def read_first(folder: Path, names: tuple[str, ...]) -> str:
    for name in names:
        path = folder / name
        if path.is_file():
            return path.read_text(encoding="utf-8", errors="replace")
    return ""


def license_text(folder: Path) -> str:
    return read_first(folder, ("LICENSE.txt", "LICENSE-MIT.txt", "CREDITS.txt"))


def field(folder: Path, keys: tuple[str, ...]) -> str | None:
    """Строка вида «Лицензия: MIT» из SOURCE.txt или LICENSE.txt."""
    text = read_first(folder, ("SOURCE.txt", "LICENSE.txt", "LICENSE-MIT.txt", "CREDITS.txt"))
    for line in text.splitlines():
        low = line.lower()
        if any(key in low for key in keys) and ":" in line:
            return line.split(":", 1)[1].strip()
    return None


def license_name(folder: Path) -> str:
    found = field(folder, ("лицензия", "license:"))
    if found:
        return found
    text = license_text(folder)
    low = text.lower()
    if "mit license" in low:
        return "MIT"
    if "cc by 4.0" in low or "creative commons attribution 4.0" in low:
        return "CC BY 4.0"
    if "cc0" in low or "creative commons 0" in low:
        return "CC0"
    return "see LICENSE.txt"


def build_manifest(family: str, variant: Path, variant_name: str) -> tuple[dict, list[Path]]:
    config = json.loads((variant / "config.json").read_text(encoding="utf-8"))
    definitions = config.get("definitions") or {}

    buckets: dict[str, list[Path]] = {name: [] for name in ("regular", "space", "enter", "backspace", "modifier", "function")}
    used: dict[str, str] = {}
    files: list[Path] = []

    for code, definition in definitions.items():
        name = definition.get("audio_file")
        if not name:
            continue
        source = variant / name
        if not source.is_file() or name in used:
            continue
        used[name] = category(code)
        files.append(source)

    if not files:
        raise SystemExit(f"пустой пак: {variant}")

    for name, cat in used.items():
        buckets[cat].append(Path("samples") / name)

    if not buckets["regular"]:
        # всё ушло в специальные категории — обычные клавиши берут первый доступный сэмпл
        buckets["regular"] = list(buckets["space"] or buckets["enter"] or [next(iter([Path("samples") / k for k in used]))])

    manifest = {
        "id": f"{slug(family)}-{slug(variant_name)}",
        "name": family if variant_name.lower() in family.lower() else f"{family} {variant_name}",
        "family": family,
        "variant": variant_name,
        "author": config.get("author") or "unknown",
        "license": license_name(variant),
        "source": field(variant, ("источник", "source")) or "",
        "keys": {f"down.{key}": [str(p) for p in value] for key, value in buckets.items() if value},
    }
    return manifest, files


def main() -> None:
    families = sorted(p for p in MACOS_PACKS.iterdir() if p.is_dir())
    if not families:
        raise SystemExit("нет паков для переноса")

    # Старые паки уходят: синтезированные и устаревшие записи kbsim.
    for old in TARGET.iterdir():
        if old.is_dir():
            shutil.rmtree(old)
    for leftover in TARGET.glob("*.json"):
        if leftover.name != "checksums.json":
            leftover.unlink()

    checksums: dict[str, str] = {}
    count = 0
    for family in families:
        for variant in sorted(p for p in family.iterdir() if p.is_dir() and (p / "config.json").is_file()):
            manifest, files = build_manifest(family.name, variant, variant.name)
            target = TARGET / manifest["id"]
            target.mkdir(parents=True, exist_ok=True)
            (target / "samples").mkdir(exist_ok=True)
            for source in files:
                destination = target / "samples" / source.name
                shutil.copy2(source, destination)
                checksums[f"{manifest['id']}/samples/{source.name}"] = hashlib.sha256(destination.read_bytes()).hexdigest()
            (target / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
            checksums[f"{manifest['id']}/manifest.json"] = hashlib.sha256((target / "manifest.json").read_bytes()).hexdigest()
            count += 1
            print(f"{manifest['id']}: {len(files)} сэмплов, {manifest['license']}")

    (TARGET / "checksums.json").write_text(json.dumps(checksums, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    size = sum(p.stat().st_size for p in TARGET.rglob("*") if p.is_file())
    print(f"готово: {count} паков, {size // 1024 // 1024} МБ, {len(checksums)} файлов в checksums")


if __name__ == "__main__":
    main()
