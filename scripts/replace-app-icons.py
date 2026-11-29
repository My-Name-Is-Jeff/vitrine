#!/usr/bin/env python3
"""Replace leftover top-level AppIcon PNGs with the selected NovaSpotify app icon."""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: replace-app-icons.py ICON.png APP_BUNDLE_DIR", file=sys.stderr)
        return 2

    source_path = Path(sys.argv[1])
    app_dir = Path(sys.argv[2])

    if not source_path.is_file():
        print(f"icon does not exist: {source_path}", file=sys.stderr)
        return 2
    if not app_dir.is_dir():
        print(f"app bundle directory does not exist: {app_dir}", file=sys.stderr)
        return 2

    targets = sorted(
        path for path in app_dir.iterdir()
        if path.is_file() and path.name.startswith("AppIcon") and path.suffix.lower() == ".png"
    )
    if not targets:
        print(f"no loose AppIcon PNGs found in {app_dir}", file=sys.stderr)
        return 1

    try:
        with Image.open(source_path) as original:
            source = original.convert("RGBA")

        for target in targets:
            with Image.open(target) as original:
                size = original.size
                keep_alpha = "A" in original.getbands() or "transparency" in original.info

            resized = source.resize(size, Image.Resampling.LANCZOS)
            if not keep_alpha:
                resized = resized.convert("RGB")
            resized.save(target, format="PNG", optimize=True)
    except Exception as error:
        print(f"could not replace app icon resources: {error}", file=sys.stderr)
        return 1

    print(f"replaced {len(targets)} leftover AppIcon PNG(s) with {source_path.name}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
