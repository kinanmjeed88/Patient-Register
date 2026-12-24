#!/usr/bin/env python3
"""Unit tests for the generated Android/Windows auth callback scaffolds."""

from __future__ import annotations

import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

from configure_auth_deep_links import (
    ANDROID_NS,
    APP_LINKS_CALL,
    APP_LINKS_INCLUDE,
    configure_android,
    configure_windows,
)


class DeepLinkScaffoldTest(unittest.TestCase):
    def test_android_filter_is_added_once(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            manifest = root / "app/src/main/AndroidManifest.xml"
            manifest.parent.mkdir(parents=True)
            manifest.write_text(
                """<manifest xmlns:android="http://schemas.android.com/apk/res/android">
  <application><activity android:name=".MainActivity" android:exported="true">
    <intent-filter><action android:name="android.intent.action.MAIN" /></intent-filter>
  </activity></application>
</manifest>
""",
                encoding="utf-8",
            )

            self.assertTrue(configure_android(root, "clinicapp", "reset-password"))
            self.assertFalse(configure_android(root, "clinicapp", "reset-password"))

            tree = ET.parse(manifest)
            filters = [
                intent_filter
                for intent_filter in tree.getroot().iter("intent-filter")
                if any(
                    data.get(f"{{{ANDROID_NS}}}scheme") == "clinicapp"
                    and data.get(f"{{{ANDROID_NS}}}host") == "reset-password"
                    for data in intent_filter.findall("data")
                )
            ]
            self.assertEqual(len(filters), 1)
            data = filters[0].find("data")
            self.assertIsNotNone(data)
            self.assertEqual(
                data.get(f"{{{ANDROID_NS}}}scheme"), "clinicapp"
            )

    def test_windows_forwarding_is_added_before_flutter_initialization(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            runner = root / "runner"
            runner.mkdir()
            main = runner / "main.cpp"
            main.write_text(
                """#include <windows.h>
#include <flutter/dart_project.h>

int APIENTRY wWinMain(
    _In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
    _In_ wchar_t *command_line, _In_ int show_command) {
  flutter::DartProject project(L\"data\");
  return 0;
}
""",
                encoding="utf-8",
            )

            self.assertTrue(configure_windows(root))
            self.assertFalse(configure_windows(root))
            text = main.read_text(encoding="utf-8")
            self.assertEqual(text.count(APP_LINKS_INCLUDE), 1)
            self.assertEqual(text.count(APP_LINKS_CALL), 1)
            self.assertLess(text.index(APP_LINKS_CALL), text.index("DartProject"))

    def test_missing_windows_entry_point_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            (root / "runner").mkdir()
            (root / "runner/main.cpp").write_text(
                "int main() { return 0; }\n", encoding="utf-8"
            )
            with self.assertRaises(ValueError):
                configure_windows(root)


if __name__ == "__main__":
    unittest.main()
