#!/usr/bin/env python3
"""Fetch and verify the pinned PaddlePaddle PP-OCRv5 mobile models."""

import argparse
import hashlib
from http.client import HTTPException
from pathlib import Path
import shutil
import sys
from tempfile import NamedTemporaryFile
from urllib.request import urlopen


DEFAULT_DEST = Path(__file__).resolve().parents[1] / "core" / "models" / "ppocrv5"
MODELS = {
    "det": (
        "e6f4fa85f00e168c862bc462aebca69eef9b3d3d",
        {
            "inference.onnx": "a431985659dc921974177a95adcfbb90fd9e51989a5e04d70d0b75f597b6e61d",
            "inference.yml": "98069072e1b6b37d727fd9d9f11725faa46d6ea0de012f2ed26caea011c37699",
        },
    ),
    "rec": (
        "ed152b8b495f84de93cda5709d768548a9127622",
        {
            "inference.onnx": "da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092",
            "inference.yml": "5dfeb2777f6d0db8177d8128a8acfcf6e6276dc4ac73ea3bf0dc06d6a5e85d8e",
        },
    ),
}


def verify(path: Path, expected: str) -> None:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    actual = digest.hexdigest()
    if actual != expected:
        raise ValueError(f"SHA-256 mismatch: expected {expected}, got {actual}")


def fetch(path: Path, url: str, expected: str) -> None:
    if path.exists():
        verify(path, expected)
        print(f"Already verified: {path}")
        return

    path.parent.mkdir(parents=True, exist_ok=True)
    output = NamedTemporaryFile(dir=path.parent, delete=False)
    temporary = Path(output.name)
    try:
        with output:
            with urlopen(url, timeout=60) as response:
                shutil.copyfileobj(response, output)
        verify(temporary, expected)
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)
    print(f"Downloaded and verified: {path}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dest", type=Path, default=DEFAULT_DEST, help="model directory")
    args = parser.parse_args()
    for kind, (revision, files) in MODELS.items():
        base = f"https://huggingface.co/PaddlePaddle/PP-OCRv5_mobile_{kind}_onnx/resolve/{revision}"
        for name, expected in files.items():
            path = args.dest / kind / name
            try:
                fetch(path, f"{base}/{name}", expected)
            except (OSError, ValueError, HTTPException) as error:
                print(f"{path}: {error}", file=sys.stderr)
                return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
