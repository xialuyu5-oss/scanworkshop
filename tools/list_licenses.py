#!/usr/bin/env python3
"""Inventory locked dependencies. Use --check to run the gate without writing."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import sys
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
REPORT = ROOT / "THIRD_PARTY_LICENSES.md"
# bzip2-1.0.6 is the permissive BSD-style licence used by bzip2 and carried in
# some packages' LICENSE-other.md component notices.
ALLOWED = set("""MIT Apache-2.0 BSD-2-Clause BSD-3-Clause ISC Zlib 0BSD BSL-1.0
                 CC0-1.0 Unlicense Unicode-3.0 Unicode-DFS-2016 bzip2-1.0.6""".split())
PDFIUM_BINARY_LICENSE = "BSD-3-Clause AND Apache-2.0"
PDFIUM_UPSTREAM_EVIDENCE = (
    "Upstream PDFium licence: "
    "https://pdfium.googlesource.com/pdfium/+/main/LICENSE (checked 2026-12-05)"
)
PDFIUM_SOURCES = {
    "pdfium_dart": "native assets on Android, Linux and Windows",
    "pdfium_flutter": "XCFramework on iOS and macOS",
    "pdfrx": "assets/pdfium.wasm for web",
}


def permitted(expression):
    """Evaluate SPDX alternatives, including Cargo's legacy slash for OR."""
    tokens = iter(re.findall(r"[^\s()/]+|[()/]", expression))
    token = next(tokens, None)

    def take():
        nonlocal token
        value, token = token, next(tokens, None)
        return value

    def atom():
        if token == "(":
            take()
            result = alternatives()
            if take() != ")":
                raise ValueError
            return result
        if not token or token in {"AND", "OR", "WITH"} or not re.fullmatch(r"[\w.+-]+", token):
            raise ValueError
        name = take()
        if token == "WITH":
            take()
            if not token or not re.fullmatch(r"[A-Za-z0-9]+(?:-[A-Za-z0-9]+)+", take()):
                raise ValueError
            return False  # No exception-bearing licence is in the allow list.
        return name in ALLOWED

    def conjunction():
        result = atom()
        while token == "AND":
            take()
            result = atom() and result
        return result

    def alternatives():
        result = conjunction()
        while token in {"OR", "/"}:
            take()
            result = conjunction() or result
        return result

    try:
        return alternatives() and token is None
    except ValueError:
        return False


# Exact matches on whitespace-normalised licence bodies. A modified grant or
# additional restriction needs review. Hashes identify text, never packages.
REVIEWED = {
    "a2a686418bbdbf37f28aaf01ff3aef45cfe077a641470465923c8c23fcbe08f9": "ISC",
    "e55faa763bcd59bae623300f4a73de60a6059b2bd745560b262989ed1691ee5f": "Zlib",
    "5cd9349d00c54b3a61b0771e317882069fcdc82b1cc903382ef0885861977974": "MIT",
    "56959050891f7b737ac4e803051170c7197f02df73d80bd9a78d968e305bf558": "MIT",
    "64dbc3aba3182a59f5636cc09ad15660b5b5aca6d6f57de1cea2a67386f270e8": "BSD-3-Clause",
    "98fbd586372c22ed6ebb52f48c8a97ed944f908f521f7fb5c2fa6866b8983d41": "BSD-3-Clause",
    "e67a28b98bc45809b4963df778c62512492386503bfb2d148039abcf2d3525a7": "BSD-3-Clause",
    "a63ef1112ebbd402f4b08567180951af8e947e407c24ee835882c6ffa65195d0": "BSD-2-Clause",
    "948703bcf1cb4a2dafd21676dd01e40a58fe21bd9b425c000b9070eccb441092": "Apache-2.0",
    "5308e15dc18755d0b4388cbfc7b5d4ec9f5d0a9e024c964f25fb07c1e1c386ac": "Apache-2.0",
    "b61dd4568c3d4f403297b2e3201b7fdecb92f3877479c4fed1df55bc1824f827": "Apache-2.0",
    # Complete, mixed notices: archive/LICENSE-other.md, image/LICENSE-other.md,
    # sqlcipher_flutter_libs/LICENSE, and file_selector_android/LICENSE respectively.
    "95e24e7d68c187a52a39fe59e00779eedf6e424ff6939f99adcdd30b63c765cb":
        "MIT AND BSD-3-Clause AND bzip2-1.0.6 AND Zlib",
    "7854167044151014c8293e3e4db31f28228993c04d86502f96f8b12f2b4afad3":
        "Apache-2.0 AND BSD-3-Clause",
    "0cf602facb95f111388964d2323b66bda91908d61b19b6d2c9f4d284ab43305d":
        "MIT AND Apache-2.0 AND BSD-3-Clause",
    "a4c02c578512ce533c6a9f4a0a99624798dc2d17b7cfe8cb58b900affba9c135":
        "BSD-3-Clause AND Apache-2.0",
}


def classify(source):
    lines = source.lower().strip().splitlines()
    # Strip only conventional leading attribution and Markdown headings.
    while lines and re.fullmatch(
        r"(?:(?:copyright (?:\(c\) |© )?\d{4}|\(c\) )[\w .,©@()<>+’'/-]*|all rights reserved\.?|"
        r"(?:(?:the )?mit license(?: \(mit\))?|bsd [23]-clause license|isc license|zlib license)|=+)?",
        lines[0].strip(),
    ):
        lines.pop(0)
    body = " ".join(" ".join(lines).split())
    digest = hashlib.sha256(body.encode()).hexdigest()
    if digest in REVIEWED:
        return REVIEWED[digest]
    for heading, name in [
        ("mozilla public license version 2.0", "MPL-2.0"),
        ("gnu affero general public license", "AGPL"),
        ("gnu lesser general public license", "LGPL"),
        ("gnu library general public license", "LGPL"),
        ("gnu general public license", "GPL"),
    ]:
        if body.startswith(heading):
            return name
    return "unknown"


def read_notice(path):
    try:
        return classify(path.read_text(encoding="utf-8-sig"))
    except (OSError, UnicodeError):
        return "unknown"


def hosted_packages():
    """Read the indentation and scalar fields emitted by pub for its lock file."""
    lock = (ROOT / "app/pubspec.lock").read_text(encoding="utf-8")
    section = re.search(r"^packages:\n((?:[ \t].*\n)+)", lock, re.M)
    if not section or lock[section.end():].lstrip().split(":", 1)[0] != "sdks":
        raise ValueError("unrecognised pubspec.lock packages section")
    blocks = re.split(r"^  ([a-z0-9_]+):\n", section[1], flags=re.M)
    if blocks[0]:
        raise ValueError("unrecognised pubspec.lock package entry")
    for name, block in zip(blocks[1::2], blocks[2::2]):
        fields = dict(re.findall(r'^    (\w+): +"?([^"\n]+)"?$', block, re.M))
        if fields["source"] == "hosted":
            host = re.search(r'^      url: "(https?://[^"]+)"$', block, re.M)
            if not host or not re.fullmatch(r"[\w.+-]+", fields["version"]) or not fields["dependency"]:
                raise ValueError(f"incomplete hosted entry for {name}")
            yield name, fields["version"], fields["dependency"], urlsplit(host[1])


def inventory():
    metadata = json.loads(subprocess.check_output(
        ["cargo", "metadata", "--format-version", "1", "--locked",
         "--manifest-path", "core/Cargo.toml"], cwd=ROOT,
    ))
    rust, dart, assets, failures = [], [], [], []
    for pkg in sorted(metadata["packages"], key=lambda p: (p["name"], p["version"])):
        if pkg["id"] in metadata["workspace_members"]:
            continue
        name, version = pkg["name"], pkg["version"]
        expr = pkg["license"]
        evidence = "manifest"
        if not expr:
            evidence = pkg["license_file"] or "no licence declared"
            expr = (read_notice(Path(pkg["manifest_path"]).parent / evidence)
                    if pkg["license_file"] else "unknown")
        rust.append((name, version, expr, evidence, pkg["repository"] or "unlisted"))
        if not permitted(expr):
            failures.append(f"Rust {name} {version}: {expr} ({evidence})")

    cache = os.environ.get("PUB_CACHE")
    if not cache:
        cache = (Path(os.environ["LOCALAPPDATA"]) / "Pub/Cache"
                 if os.name == "nt" else Path.home() / ".pub-cache")
    pdfium_evidence = []
    for name, version, dependency, host in sorted(hosted_packages()):
        directory = Path(cache) / "hosted" / "pub.dev" / f"{name}-{version}"
        files = []
        if host.netloc == "pub.dev" and host.path in {"", "/"} and directory.is_dir():
            files = sorted(p for p in directory.iterdir() if p.is_file() and
                           re.match(r"^(licen[sc]e|copying)(?:$|[-.])", p.name, re.I))
        notices = [(p.name, read_notice(p)) for p in files]
        if not notices or all("other" in file.lower() for file, _ in notices):
            notices.append(("missing cached licence file", "unknown"))
        dart.append((name, version, dependency,
                     "; ".join(f"{file}: {expr}" for file, expr in notices)))
        for file, expr in notices:
            if not permitted(expr):
                failures.append(f"Dart {name} {version}: {expr} ({file})")
        if name in PDFIUM_SOURCES:
            pdfium_evidence.append(
                f"{name} {version} ({PDFIUM_SOURCES[name]}): {dart[-1][-1]}"
            )

    models = runpy.run_path(str(ROOT / "tools/fetch_models.py"))["MODELS"]
    for kind, (revision, _) in models.items():
        model = f"PP-OCRv5_mobile_{kind}_onnx"
        assets.append((model, "Apache-2.0",
                       f"PaddlePaddle: https://huggingface.co/PaddlePaddle/{model}/tree/{revision}"))
    assets.extend([
        ("Lucide icons", "ISC", "Icon artwork supplied by lucide_icons_flutter"),
        ("Flutter SDK", "BSD-3-Clause", "Flutter SDK LICENSE"),
    ])
    if pdfium_evidence:
        expr = PDFIUM_BINARY_LICENSE
        assets.append(("PDFium", expr, ". ".join(pdfium_evidence)
                       + f". {PDFIUM_UPSTREAM_EVIDENCE}. Each wrapper's own grant "
                         "covers its package code."))
        if not permitted(expr):
            failures.append(f"Asset PDFium: {expr} (upstream licence)")
    return rust, dart, assets, failures


def table(headers, rows):
    def row(cells):
        return "| " + " | ".join(cell.replace("|", r"\|") for cell in cells) + " |"

    return "\n".join([row(headers), row(["---"] * len(headers)), *map(row, rows)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="report violations without writing")
    args = parser.parse_args()
    rust, dart, assets, failures = inventory()
    status = "\n".join(f"- {item}" for item in failures) or "Passed."
    report = "\n\n".join([
        "# Third-party licences",
        "Generated by `python tools/list_licenses.py` from the locked workspaces and local "
        "package notices. Includes development and platform-specific dependencies.",
        "An OR expression passes if an allowed alternative is available. Every term of an "
        "AND expression and each separate component notice must pass. Unknown terms block release.",
        "## Licence gate", status, f"## Rust ({len(rust)})",
        table(["Package", "Version", "Licence expression", "Evidence", "Repository"], rust),
        f"## Hosted Dart and Flutter packages ({len(dart)})",
        table(["Package", "Version", "Dependency in pubspec.lock", "Licence by file"], dart),
        "## Bundled assets and SDK", table(["Component", "Licence", "Source"], assets),
    ]) + "\n"
    if not args.check:
        REPORT.write_bytes(report.encode("utf-8"))
    print(f"{len(rust)} Rust packages, {len(dart)} hosted packages, {len(assets)} assets/SDK")
    print("Licence gate failures:\n" + status if failures else "Licence gate passed.")
    return int(bool(failures))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        sys.exit(f"Licence inventory failed: {error}")
