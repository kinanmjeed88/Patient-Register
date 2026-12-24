#!/usr/bin/env python3
"""Turn Flutter's JSON test reporter into concise GitHub annotations."""

from __future__ import annotations

import json
import sys
from pathlib import Path


def workflow_command_text(value: str) -> str:
    return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def main(path: Path) -> int:
    raw_lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
    names: dict[object, str] = {}
    failures: list[dict] = []
    plain_lines: list[str] = []
    for raw in raw_lines:
        try:
            event = json.loads(raw)
        except json.JSONDecodeError:
            plain_lines.append(raw)
            continue
        if not isinstance(event, dict):
            plain_lines.append(raw)
            continue
        if event.get("type") == "testStart":
            test = event.get("test") or {}
            group = test.get("group") or []
            names[event.get("testID")] = " / ".join(
                [*group, test.get("name", "test")]
            )
        elif event.get("type") == "testPushName":
            test_id = event.get("testID")
            if test_id not in names and event.get("name"):
                names[test_id] = event["name"]
        elif event.get("type") == "error" and event.get("isFailure"):
            failures.append(event)

    for event in failures[:8]:
        test_id = event.get("testID")
        name = names.get(test_id, f"test {test_id}")
        message = str(event.get("error") or "unknown test failure")
        if event.get("stackTrace"):
            message += "\n" + str(event["stackTrace"])
        message = workflow_command_text(message)
        print(f"::error::TEST {name}: {message[:6000]}")
    if not failures:
        # A compiler error or a suite-level failure can exit before the JSON
        # reporter emits an error event. Preserve the useful raw output too.
        details = "\n".join((plain_lines or raw_lines)[-80:])[-5000:]
        print(
            "::error::FLUTTER TEST OUTPUT: "
            + workflow_command_text(details or "no output was captured")
        )
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: flutter_test_report.py FLUTTER_JSON_LOG")
    raise SystemExit(main(Path(sys.argv[1])))
