#!/usr/bin/env python3
"""Export the public subset of ScanWorkshop.

One-way pipeline: copy the private tree, delete private files, strip
@@private-begin/@@private-end marker blocks, overlay public-only documents,
then regenerate derived artifacts (l10n, flutter_rust_bridge bindings).

Usage:
    python tools/export_public.py --target <output-dir> [--skip-regen] [--verify]

The script never touches the source tree. It fails loudly on unbalanced
markers rather than emitting a broken tree.
"""

from __future__ import annotations

import argparse
import re
import shutil
import subprocess
import sys
from pathlib import Path

BEGIN = "@@private-begin"
END = "@@private-end"
# A marker line is a comment consisting solely of the marker, so that prose
# and code mentioning the strings (including this script) are never matched.
MARKER_RE = re.compile(r"^\s*(//+|#+)\s*@@private-(begin|end)\s*$")

# Directories and files deleted wholesale from the public tree.
DELETE_PATHS = [
    "core/crates/scan-cli",
    "core/crates/scan-pdf-tools",
    "app/lib/features/cards",
    "app/lib/features/tools",
    "app/lib/l10n/parts/cards_en.arb",
    "app/lib/l10n/parts/cards_ja.arb",
    "app/lib/l10n/parts/cards_zh.arb",
    "app/lib/l10n/parts/tools_en.arb",
    "app/lib/l10n/parts/tools_ja.arb",
    "app/lib/l10n/parts/tools_zh.arb",
    "app/test/cards",
    "app/test/tools",
    "app/test_native/card_sheet_print_test.dart",
    "core/crates/scan-imaging/tests/compose.rs",
    "docs/process",
    "docs/product",
    "docs/specs/cli-ci-packaging.md",
    "docs/specs/core-cards.md",
    "tools/eval",
    "evaluation",
    "dist",
]

# Copy exclusions (never carried over at all).
COPY_IGNORE = shutil.ignore_patterns(
    ".git", "target", "target-*", "build", ".dart_tool", "dist",
    "*.iml", ".idea", ".vscode", "__pycache__", "ephemeral",
    "public-overlay", "agent.log", "TASK.md", "node_modules",
    ".symlinks", "Pods",
)

TEXT_SUFFIXES = {
    ".rs", ".dart", ".toml", ".yaml", ".yml", ".arb", ".md", ".py",
    ".json", ".txt", ".xml", ".gradle", ".properties", ".cmake",
}


def strip_markers(path: Path) -> tuple[int, list[str]]:
    """Remove marker blocks from one text file. Returns (blocks, errors)."""
    try:
        text = path.read_text(encoding="utf-8")
    except (UnicodeDecodeError, OSError):
        return 0, []
    if BEGIN not in text and END not in text:
        return 0, []

    errors: list[str] = []
    out: list[str] = []
    inside = False
    blocks = 0
    for lineno, line in enumerate(text.splitlines(keepends=True), 1):
        m = MARKER_RE.match(line.strip())
        if not m:
            if not inside:
                out.append(line)
            continue
        if m.group(2) == "begin":
            if inside:
                errors.append(f"{path}:{lineno}: nested begin marker")
            else:
                inside = True
                blocks += 1
        else:
            if not inside:
                errors.append(f"{path}:{lineno}: end marker without begin")
            inside = False
    if inside:
        errors.append(f"{path}: unterminated private block at end of file")
    if errors:
        return blocks, errors
    path.write_text("".join(out), encoding="utf-8")
    return blocks, []


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", default=".", help="private repo root")
    parser.add_argument("--target", required=True, help="output directory")
    parser.add_argument("--skip-regen", action="store_true",
                        help="skip l10n/frb regeneration")
    args = parser.parse_args()

    source = Path(args.source).resolve()
    target = Path(args.target).resolve()
    if target == source or source in target.parents and target != source:
        pass  # target inside source is fine (build dir), equality is not
    if target == source:
        print("error: target must differ from source", file=sys.stderr)
        return 2

    # 1. fresh copy
    if target.exists():
        shutil.rmtree(target)
    shutil.copytree(source, target, ignore=COPY_IGNORE)
    print(f"copied {source} -> {target}")

    # 2. wholesale deletions
    deleted, missing = [], []
    for rel in DELETE_PATHS:
        p = target / rel
        if p.is_dir():
            shutil.rmtree(p)
            deleted.append(rel)
        elif p.is_file():
            p.unlink()
            deleted.append(rel)
        else:
            missing.append(rel)
    print(f"deleted {len(deleted)} paths")
    if missing:
        print(f"warning: {len(missing)} manifest paths absent: {missing}")

    # 3. marker stripping
    total_blocks, all_errors = 0, []
    for p in sorted(target.rglob("*")):
        if not p.is_file() or p.suffix not in TEXT_SUFFIXES:
            continue
        blocks, errors = strip_markers(p)
        total_blocks += blocks
        all_errors.extend(errors)
    print(f"stripped {total_blocks} private blocks")
    if all_errors:
        print("MARKER ERRORS:", file=sys.stderr)
        for e in all_errors:
            print(f"  {e}", file=sys.stderr)
        return 1

    # 4. overlay public-only documents
    overlay = source / "public-overlay"
    if overlay.is_dir():
        for item in overlay.rglob("*"):
            if item.is_file():
                rel = item.relative_to(overlay)
                dest = target / rel
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(item, dest)
        print("applied public-overlay")
    else:
        print("warning: no public-overlay directory found")

    # 5. regeneration (l10n + frb bindings)
    if not args.skip_regen:
        steps = [
            (["python", "tools/merge_arb.py"], target, "merge arb"),
            (["flutter", "gen-l10n"], target / "app", "gen-l10n"),
            (["flutter_rust_bridge_codegen", "generate"], target / "app", "frb codegen"),
        ]
        for cmd, cwd, label in steps:
            exe = shutil.which(cmd[0])
            if exe is None and cmd[0] == "flutter":
                candidate = Path("C:/Users/carte/flutter/bin/flutter.bat")
                if candidate.exists():
                    cmd[0] = str(candidate)
                    exe = cmd[0]
            if exe is None:
                print(f"error: {cmd[0]} not found, cannot run {label}", file=sys.stderr)
                return 1
            print(f"running {label} ...")
            result = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
            if result.returncode != 0:
                print(f"error: {label} failed:\n{result.stdout}\n{result.stderr}",
                      file=sys.stderr)
                return 1
    print("export complete")
    return 0


if __name__ == "__main__":
    sys.exit(main())
