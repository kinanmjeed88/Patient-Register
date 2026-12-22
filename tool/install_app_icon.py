#!/usr/bin/env python3
"""Install the committed app icon into a freshly generated scaffold.

`android/` and `windows/` are not in git: every CI build regenerates them
with `flutter create`, which would restore the default Flutter icon. This
script copies the generated icon assets from `assets/app_icon/` over the
template files right after generation. It only touches the platform roots
named on the command line, so one script serves both build jobs.
"""

import argparse
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ICONS = ROOT / "assets" / "app_icon"


def fail(message):
    print(f"install_app_icon: {message}", file=sys.stderr)
    sys.exit(1)


def install_android(platform_root):
    source = ICONS / "android"
    target = platform_root / "app" / "src" / "main" / "res"
    manifest = platform_root / "app" / "src" / "main" / "AndroidManifest.xml"
    if not source.is_dir():
        fail(f"missing generated icon assets: {source}")
    if not target.is_dir():
        fail(f"Android resources not found (run after flutter create): {target}")
    if not manifest.is_file():
        fail(f"Android manifest not found: {manifest}")

    shutil.copytree(source, target, dirs_exist_ok=True)
    for name in ("ic_launcher.png", "ic_launcher_round.png",
                 "ic_launcher_foreground.png", "ic_launcher_background.png"):
        if not list(target.glob(f"mipmap-*/{name}")):
            fail(f"icon copy incomplete: no {name} under {target}")

    text = manifest.read_text(encoding="utf-8")
    if 'android:roundIcon' not in text:
        needle = 'android:icon="@mipmap/ic_launcher"'
        if needle not in text:
            fail("manifest does not reference @mipmap/ic_launcher; "
                 "template changed, update this script")
        text = text.replace(
            needle,
            needle + '\n        android:roundIcon="@mipmap/ic_launcher_round"',
            1,
        )
        manifest.write_text(text, encoding="utf-8")
    print(f"Android app icon installed into {target}")


def install_windows(platform_root):
    source = ICONS / "app_icon.ico"
    runner_rc = platform_root / "runner" / "Runner.rc"
    resources = platform_root / "runner" / "resources"
    if not source.is_file():
        fail(f"missing generated icon: {source}")
    if not runner_rc.is_file():
        fail(f"Windows scaffold not found (run after flutter create): {runner_rc}")
    if "app_icon.ico" not in runner_rc.read_text(encoding="utf-8", errors="ignore"):
        fail("Runner.rc does not reference resources\\app_icon.ico; "
             "template changed, update this script")

    resources.mkdir(parents=True, exist_ok=True)
    shutil.copy2(source, resources / "app_icon.ico")
    if (resources / "app_icon.ico").read_bytes() != source.read_bytes():
        fail("copied Windows icon does not match the generated icon")
    print(f"Windows app icon installed into {resources / 'app_icon.ico'}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--android-root", type=Path)
    parser.add_argument("--windows-root", type=Path)
    args = parser.parse_args()
    if args.android_root is None and args.windows_root is None:
        parser.error("give --android-root and/or --windows-root")
    if args.android_root is not None:
        install_android(args.android_root)
    if args.windows_root is not None:
        install_windows(args.windows_root)


if __name__ == "__main__":
    main()
