#!/usr/bin/env python3
"""Раскладывает скачанные паки Mechvibes в компактные паки Tock.

Один файл с таймингами режется на короткие отрезки — по файлу на клавишу,
поэтому пак занимает мегабайты вместо десятков. Паки с отдельным файлом
на клавишу просто конвертируются в wav.

Запуск: python3 macos/scripts/vendor-packs.py <папка-staging> <Resources/Packs>
"""
import json
import shutil
import subprocess
import sys
import wave
from pathlib import Path

import numpy as np

SR = 44100


def decode_to_wav(source: Path, target: Path) -> None:
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-i", str(source),
         "-acodec", "pcm_s16le", "-ar", str(SR), str(target)],
        check=True,
    )


def read_wav(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as f:
        channels = f.getnchannels()
        width = f.getsampwidth()
        frames = f.readframes(f.getnframes())
    if width != 2:
        raise SystemExit(f"ожидался 16-bit wav: {path}")
    data = np.frombuffer(frames, dtype=np.int16)
    if channels > 1:
        data = data.reshape(-1, channels)
    return data


def write_wav(path: Path, data: np.ndarray) -> None:
    channels = 1 if data.ndim == 1 else data.shape[1]
    with wave.open(str(path), "wb") as f:
        f.setnchannels(channels)
        f.setsampwidth(2)
        f.setframerate(SR)
        f.writeframes(data.astype(np.int16).tobytes())


def slot(wav: Path, start_ms: float, end_ms: float, out: Path) -> bool:
    data = read_wav(wav)
    start = max(0, int(start_ms * SR / 1000))
    end = min(len(data), int(end_ms * SR / 1000))
    if end - start < 64:
        return False
    write_wav(out, data[start:end])
    return True


def convert(source: Path, target: Path) -> None:
    if (target / "config.json").exists() and any(target.glob("key-*.wav")):
        print(f"{target.relative_to(target.parent.parent)}: уже собран")
        return
    target.mkdir(parents=True, exist_ok=True)
    config = json.loads((source / "config.json").read_text())
    definitions = config.get("definitions") or {}

    # Старый формат KeyCream: `defines` со смещением и длительностью в мс.
    if not definitions and config.get("defines"):
        defines = config["defines"]
        definitions = {}
        for code, value in defines.items():
            if isinstance(value, list) and len(value) == 2:
                definitions[code] = {"timing": [[value[0], value[0] + value[1]]]}
            elif isinstance(value, str):
                definitions[code] = {"audio_file": value}

    tmp = target / "_source.wav"
    shared = config.get("audio_file") or config.get("sound")
    multi = any("audio_file" in d for d in definitions.values())

    made: dict[str, str] = {}
    if multi:
        files = sorted({d["audio_file"] for d in definitions.values() if "audio_file" in d})
        for index, name in enumerate(files):
            decode_to_wav(source / name, target / f"key-{index:03d}.wav")
            made[f"f:{name}"] = f"key-{index:03d}.wav"
    else:
        if not shared:
            raise SystemExit(f"нет audio_file: {source}")
        decode_to_wav(source / shared, tmp)

    out_definitions: dict[str, dict] = {}
    for code, definition in definitions.items():
        if multi:
            key = f"f:{definition['audio_file']}"
            name = made.get(key)
            if not name:
                continue
        else:
            timing = definition.get("timing") or []
            if not timing or len(timing[0]) != 2:
                continue
            key = f"t:{timing[0][0]}-{timing[0][1]}"
            name = made.get(key)
            if not name:
                name = f"key-{len(made):03d}.wav"
                if not slot(tmp, timing[0][0], timing[0][1], target / name):
                    continue
                made[key] = name
        out_definitions[code] = {"audio_file": name}

    if tmp.exists():
        tmp.unlink()

    space = next((out_definitions[c]["audio_file"] for c in ("Space", "57") if c in out_definitions), None)
    if space is None:
        space = next(iter(out_definitions.values()))["audio_file"]

    new_config = {
        "config_version": "2",
        "name": config.get("name") or source.name,
        "author": config.get("author") or "",
        "audio_file": space,
        "definitions": out_definitions,
    }
    (target / "config.json").write_text(json.dumps(new_config, ensure_ascii=False, indent=2))

    for extra in ("LICENSE.txt", "LICENSE-MIT.txt", "SOURCE.txt"):
        if (source / extra).exists():
            shutil.copy2(source / extra, target / extra)
    for extra in ("LICENSE.txt", "LICENSE-MIT.txt"):
        if (source / extra).exists():
            shutil.copy2(source / extra, target / "LICENSE.txt")
            break

    total = sum(p.stat().st_size for p in target.iterdir() if p.is_file())
    print(f"{target.relative_to(target.parent.parent)}: {len(out_definitions)} клавиш, {total // 1024} КБ")


def main() -> None:
    staging = Path(sys.argv[1])
    destination = Path(sys.argv[2])
    mapping = [
        ("Cherry MX Blue — ABS", "Cherry MX Blue", "ABS keycaps"),
        ("Cherry MX Blue — PBT", "Cherry MX Blue", "PBT keycaps"),
        ("Cherry MX Black — ABS", "Cherry MX Black", "ABS keycaps"),
        ("Cherry MX Black — PBT", "Cherry MX Black", "PBT keycaps"),
        ("Cherry MX Brown — ABS", "Cherry MX Brown", "ABS keycaps"),
        ("Cherry MX Brown — PBT", "Cherry MX Brown", "PBT keycaps"),
        ("Cherry MX Red — ABS", "Cherry MX Red", "ABS keycaps"),
        ("Cherry MX Red — PBT", "Cherry MX Red", "PBT keycaps"),
        ("Topre Purple Hybrid — PBT", "Topre Purple Hybrid", "PBT keycaps"),
        ("Everglide Oreo — Oreo", "Everglide Oreo", "Oreo"),
        ("Everglide Oreo — Oreo Classic", "Everglide Oreo", "Oreo Classic"),
        ("NovelKeys Cream — Original by Ryan", "NovelKeys Cream", "Original"),
        ("Aula F75 — Stock", "Aula F75", "Stock"),
        ("MAD60 HE — Stock", "MAD60 HE", "Stock"),
    ]
    for source_name, family, variant in mapping:
        source = staging / source_name
        if not source.is_dir():
            print(f"пропуск: нет папки {source_name}")
            continue
        convert(source, destination / family / variant)


if __name__ == "__main__":
    main()
