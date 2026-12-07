"""Create Flutter's desktop plugin links as NTFS junctions.

Flutter links every desktop plugin into `<platform>/flutter/ephemeral/.plugin_symlinks`.
On Windows that needs Developer Mode (symlink privilege); without it every
`flutter pub get` / `flutter build` stops with "Building with plugins requires
symlink support". Junctions need no privilege and Flutter accepts them, so this
script pre-creates them. Run it after the plugin list changes:

    python tools/win_plugin_links.py

Not needed when Developer Mode is on, and never needed on macOS/Linux.
"""
import json
import os
import sys
from pathlib import Path

APP = Path(__file__).resolve().parent.parent / "app"


def main() -> int:
    if os.name != "nt":
        print("not Windows: nothing to do")
        return 0
    import _winapi

    deps = json.loads((APP / ".flutter-plugins-dependencies").read_text(encoding="utf-8"))
    created = 0
    for platform in ("windows", "linux"):
        link_dir = APP / platform / "flutter" / "ephemeral" / ".plugin_symlinks"
        link_dir.mkdir(parents=True, exist_ok=True)
        for plugin in deps["plugins"].get(platform, []):
            link = link_dir / plugin["name"]
            target = Path(plugin["path"])
            if link.exists() or link.is_symlink():
                continue
            _winapi.CreateJunction(str(target), str(link))
            created += 1
            print(f"{platform}: {plugin['name']} -> {target}")
    print(f"{created} junction(s) created")
    return 0


if __name__ == "__main__":
    sys.exit(main())
