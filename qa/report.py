#!/usr/bin/env python3
"""Summarise a QA run into report.md."""
from __future__ import annotations

import json
from collections import Counter, defaultdict
from pathlib import Path

CURRENT_RUN = Path.home() / ".cache" / "burrow-qa" / "current_run"


def latest_run() -> Path:
    if CURRENT_RUN.exists():
        return Path(CURRENT_RUN.read_text().strip())
    runs = sorted((Path.home() / ".cache" / "burrow-qa" / "runs").iterdir())
    return runs[-1]


def main() -> None:
    run = latest_run()
    rows = [
        json.loads(line)
        for line in (run / "results.jsonl").read_text().splitlines()
        if line.strip()
    ]
    # results.jsonl is an append log. A check can be retried later in the run,
    # so keep only the newest record per id.
    latest: dict[str, dict] = {}
    for row in rows:
        latest[row["id"]] = row
    rows = list(latest.values())
    by_status = Counter(row["status"] for row in rows)
    by_phase: dict[str, list[dict]] = defaultdict(list)
    for row in rows:
        by_phase[row["id"].split("-")[0]].append(row)

    lines = [
        "# Burrow release-gate QA report",
        "",
        f"Run: `{run}`",
        "",
        "## Verdict",
        "",
    ]
    failed = [r for r in rows if r["status"] == "fail"]
    blocked = [r for r in rows if r["status"] == "blocked"]
    if failed:
        lines.append(
            f"FAIL. {len(failed)} failing checks, {len(blocked)} blocked, "
            f"{by_status['pass']} passed, {by_status['skip']} skipped."
        )
    else:
        lines.append(
            f"PASS on executed checks. {len(blocked)} blocked, "
            f"{by_status['pass']} passed, {by_status['skip']} skipped."
        )
    lines += ["", "## Counts", "", "| Status | Count |", "| --- | --- |"]
    for status in ("pass", "fail", "blocked", "skip"):
        lines.append(f"| {status} | {by_status[status]} |")

    lines += ["", "## Failures", ""]
    if failed:
        for row in failed:
            lines.append(f"- `{row['id']}` {row['note']}")
            for item in row["evidence"]:
                lines.append(f"  - evidence: `{item}`")
    else:
        lines.append("None.")

    lines += ["", "## Blocked", ""]
    for row in blocked:
        lines.append(f"- `{row['id']}` {row['note']}")

    lines += ["", "## All checks", "", "| ID | Status | Note |", "| --- | --- | --- |"]
    for phase in sorted(by_phase):
        for row in by_phase[phase]:
            note = row["note"].replace("|", "/")
            lines.append(f"| {row['id']} | {row['status']} | {note} |")

    (run / "report.md").write_text("\n".join(lines) + "\n")
    print(run / "report.md")


if __name__ == "__main__":
    main()
