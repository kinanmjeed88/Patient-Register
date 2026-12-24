#!/usr/bin/env python3
"""Turn Flutter's JSON test reporter into concise GitHub annotations."""

from __future__ import annotations

import json
import sys
from pathlib import Path


def workflow_command_text(value: str) -> str:
    return value.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")


def main(path: Path) -> int:
    names: dict[object, str] = {}
    failures: list[dict] = []
    with path.open(encoding="utf-8", errors="replace") as handle:
        for raw in handle:
            try:
                event = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if event.get("type") == "testStart":
                test = event.get("test", {})
                names[event.get("testID")] = " / ".join(
                    [*test.get("group", []), test.get("name", "test")]
                )
            elif event.get("type") == "error" and event.get("isFailure"):
                failures.append(event)

    for event in failures[:8]:
        test_id = event.get("testID")
        name = names.get(test_id, f"test {test_id}")
        message = event.get("error") or "unknown test failure"
        if event.get("stackTrace"):
            message += "\n" + event["stackTrace"]
        message = workflow_command_text(message)
        print(f"::error::TEST {name}: {message[:6000]}")
    if not failures:
        print("::error::Flutter test failed without a JSON error event")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: flutter_test_report.py FLUTTER_JSON_LOG")
    raise SystemExit(main(Path(sys.argv[1])))
