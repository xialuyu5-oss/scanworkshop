"""Merge per-feature ARB parts into the files `flutter gen-l10n` reads.

Each feature owns `app/lib/l10n/parts/<feature>_<locale>.arb` for the locales
zh (template), en and ja. This script writes `app/lib/l10n/app_<locale>.arb`
and fails when a key is defined twice or a locale misses a key, so a missing
translation is a build error instead of a silent fallback.

    python tools/merge_arb.py && (cd app && flutter gen-l10n)
"""
import json
import sys
from pathlib import Path

L10N = Path(__file__).resolve().parent.parent / "app" / "lib" / "l10n"
LOCALES = ("zh", "en", "ja")


def main() -> int:
    merged = {locale: {} for locale in LOCALES}
    owner = {locale: {} for locale in LOCALES}
    errors = []
    for part in sorted((L10N / "parts").glob("*.arb")):
        feature, _, locale = part.stem.rpartition("_")
        if locale not in LOCALES:
            errors.append(f"{part.name}: unknown locale '{locale}'")
            continue
        for key, value in json.loads(part.read_text(encoding="utf-8")).items():
            if key == "@@locale":
                continue
            if key in merged[locale]:
                errors.append(f"{part.name}: '{key}' already defined in {owner[locale][key]}")
            merged[locale][key] = value
            owner[locale][key] = part.name
    keys = {locale: {k for k in merged[locale] if not k.startswith("@")} for locale in LOCALES}
    for locale in LOCALES[1:]:
        for key in sorted(keys["zh"] - keys[locale]):
            errors.append(f"{locale}: missing '{key}' (defined in {owner['zh'][key]})")
        for key in sorted(keys[locale] - keys["zh"]):
            errors.append(f"{locale}: '{key}' has no zh template (in {owner[locale][key]})")
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    for locale in LOCALES:
        out = {"@@locale": locale, **dict(sorted(merged[locale].items(), key=lambda kv: kv[0].lstrip("@")))}
        (L10N / f"app_{locale}.arb").write_text(
            json.dumps(out, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n"
        )
    print(f"merged {len(keys['zh'])} keys for {', '.join(LOCALES)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
