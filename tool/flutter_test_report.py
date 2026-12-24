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
    groups: dict[object, str] = {}
    names: dict[object, str] = {}
    test_groups: dict[object, list[object]] = {}
    errors: list[dict] = []
    failed_results: dict[object, str] = {}
    messages: dict[object, list[str]] = {}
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
        event_type = event.get("type")
        if event_type == "group":
            group = event.get("group") or {}
            groups[group.get("id")] = str(group.get("name") or "")
        elif event_type == "testStart":
            test = event.get("test") or {}
            test_id = test.get("id", event.get("testID"))
            names[test_id] = str(test.get("name") or "test")
            test_groups[test_id] = list(test.get("groupIDs") or [])
        elif event_type == "print":
            messages.setdefault(event.get("testID"), []).append(
                str(event.get("message") or "")
            )
        elif event_type == "error":
            # Non-TestFailure errors also fail a test, but have isFailure=false.
            errors.append(event)
        elif event_type == "testDone" and event.get("result") in {
            "failure",
            "error",
        }:
            failed_results[event.get("testID")] = event["result"]

    for test_id, group_ids in test_groups.items():
        parts = [groups.get(group_id, "") for group_id in group_ids]
        parts.append(names.get(test_id, "test"))
        names[test_id] = " / ".join(part for part in parts if part)

    error_test_ids = {event.get("testID") for event in errors}
    for event in errors[:8]:
        test_id = event.get("testID")
        name = names.get(test_id, f"test {test_id}")
        message = str(event.get("error") or "unknown test failure")
        if event.get("stackTrace"):
            message += "\n" + str(event["stackTrace"])
        print(
            "::error::"
            + workflow_command_text(f"TEST {name}: {message}"[:6000])
        )
    for test_id, result in failed_results.items():
        if test_id not in error_test_ids:
            name = names.get(test_id, f"test {test_id}")
            print(
                "::error::"
                + workflow_command_text(f"TEST {name}: result={result}")
            )

    failed_test_ids = set(failed_results) | error_test_ids
    for test_id in sorted(failed_test_ids, key=str):
        output = "\n".join(messages.get(test_id, [])[-8:])[-4000:]
        if output:
            name = names.get(test_id, f"test {test_id}")
            print(
                "::error::"
                + workflow_command_text(
                    f"TEST {name} OUTPUT: {output}"[:6000]
                )
            )

    if not errors and not failed_results:
        # A compiler error or an interrupted runner can exit before the JSON
        # reporter emits an error event. Preserve useful raw output as well.
        details = "\n".join((plain_lines or raw_lines)[-80:])[-5000:]
        print(
            "::error::"
            + workflow_command_text(
                "FLUTTER TEST OUTPUT: "
                + (details or "no output was captured")
            )
        )
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: flutter_test_report.py FLUTTER_JSON_LOG")
    raise SystemExit(main(Path(sys.argv[1])))
