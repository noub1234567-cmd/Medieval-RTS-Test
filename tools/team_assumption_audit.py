#!/usr/bin/env python3
# Phase 0 (pvp branch): non-blocking team-assumption audit.
#
# Purpose: the future PvP architecture must not ACCUMULATE new hardcoded
# assumptions about Team 0 (player) and Team 1 (enemy) while the codebase is
# being prepared for two human-controlled teams. Phase 0 deliberately does
# NOT refactor any existing team-specific code, so this tool only WATCHES for
# newly introduced occurrences and reports them.
#
# How it decides what is "new": a JSON baseline
# (tools/team_assumption_baseline.json) records, per file and per pattern
# category, how many occurrences existed when the baseline was generated.
# Occurrence COUNTS (not line numbers) are compared, so ordinary edits that
# shift lines do not produce false positives. A warning is raised only when
# a file gains occurrences beyond its baseline, or when a gameplay script
# appears that the baseline does not know about.
#
# What it intentionally does NOT do (Phase 0 scope):
#   * It does NOT classify existing occurrences as errors. Every legitimate
#     piece of current Team 0/Team 1 logic is absorbed by the baseline.
#   * It does NOT scan tests, comments, string literals, documentation, or
#     scene/resource files - only gameplay scripts under scripts/.
#   * It does NOT rewrite or reformat any file.
#   * It is NON-BLOCKING: it always exits 0 in the default report mode so CI
#     and deployment are never affected. Pass --strict (future opt-in) to
#     make new occurrences fail the run once the team decides to enforce it.
#
# Usage:
#   python3 tools/team_assumption_audit.py                       # report mode
#   python3 tools/team_assumption_audit.py --strict              # future: exit 1 on new
#   python3 tools/team_assumption_audit.py --update-baseline     # regenerate baseline
#   python3 tools/team_assumption_audit.py --baseline PATH
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_BASELINE = ROOT / "tools" / "team_assumption_baseline.json"
SCAN_DIR = ROOT / "scripts"

# Pattern categories. Each entry: (category name, compiled regex applied to
# comment-stripped source lines). Categories describe the hardcoded
# Team-identity assumption surface that matters for future PvP work:
#   team_comparison  - direct "team == 0 / team == 1 / team != 0 / ..." tests
#                      (including reversed operand order and member access
#                      like ".team == 1").
#   enemy_decl       - declarations of enemy_* variables or enemy_* functions
#                      (the player/enemy split in shared systems).
#   player_decl      - declarations of player_* variables or player_* functions.
PATTERNS = {
    "team_comparison": re.compile(
        r"\bteam\b[^=!<>]{0,6}(==|!=)\s*(0|1)\b|\b(0|1)\s*(==|!=)[^=!<>]{0,6}\bteam\b"
    ),
    "enemy_decl": re.compile(
        r"\bvar\s+enemy_\w+|\bfunc\s+enemy\w*|\bfunc\s+\w*enemy\w*\s*\("
    ),
    "player_decl": re.compile(
        r"\bvar\s+player_\w+|\bfunc\s+player\w*|\bfunc\s+\w*player\w*\s*\("
    ),
}


def strip_comment(line: str) -> str:
    """Remove GDScript line comments so tests/docs in comments never match."""
    # String-aware stripping: do not cut inside a simple string literal.
    in_string = False
    quote = ""
    for index, char in enumerate(line):
        if in_string:
            if char == quote:
                in_string = False
            continue
        if char in ("\"", "'"):
            in_string = True
            quote = char
        elif char == "#":
            return line[:index]
    return line


def scan_file(path: Path) -> dict:
    """Return {category: [(line_number, matched_text), ...]} for one file."""
    findings = {category: [] for category in PATTERNS}
    try:
        text = path.read_text(encoding="utf-8", errors="replace")
    except OSError as error:
        print(f"WARN: cannot read {path}: {error}")
        return findings
    for number, raw_line in enumerate(text.splitlines(), start=1):
        code = strip_comment(raw_line)
        for category, pattern in PATTERNS.items():
            match = pattern.search(code)
            if match:
                findings[category].append((number, match.group(0).strip()))
    return findings


def scan_all() -> dict:
    """Return {relative_file: {category: [(line, text), ...]}} for scripts/."""
    result = {}
    if not SCAN_DIR.is_dir():
        print(f"WARN: scan directory missing: {SCAN_DIR}")
        return result
    for path in sorted(SCAN_DIR.glob("*.gd")):
        result[path.relative_to(ROOT).as_posix()] = scan_file(path)
    return result


def counts_for(findings: dict) -> dict:
    return {
        category: len(entries)
        for category, entries in findings.items()
        if entries
    }


def load_baseline(path: Path) -> dict:
    if not path.is_file():
        return {}
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        print(f"WARN: baseline unreadable ({error}); treating as empty")
        return {}
    return data if isinstance(data, dict) else {}


def write_baseline(path: Path, counts: dict) -> None:
    path.write_text(
        json.dumps(counts, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    print(f"Baseline written: {path} ({len(counts)} files)")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--baseline",
        default=str(DEFAULT_BASELINE),
        help="path to the baseline JSON (default: tools/team_assumption_baseline.json)",
    )
    parser.add_argument(
        "--update-baseline",
        action="store_true",
        help="regenerate the baseline from the current tree and exit",
    )
    parser.add_argument(
        "--strict",
        action="store_true",
        help="exit 1 when NEW occurrences are found (future enforcement mode; "
        "default report mode always exits 0)",
    )
    args = parser.parse_args()
    baseline_path = Path(args.baseline)

    scanned = scan_all()
    counts = {file: counts_for(data) for file, data in scanned.items()}

    if args.update_baseline:
        write_baseline(baseline_path, counts)
        return 0

    baseline = load_baseline(baseline_path)
    new_occurrences = []       # (file, category, count, baseline_count)
    unknown_files = []         # files missing from the baseline
    for file, file_counts in sorted(counts.items()):
        if file not in baseline:
            if file_counts:
                unknown_files.append(file)
            continue
        for category, count in file_counts.items():
            baseline_count = int(baseline[file].get(category, 0))
            if count > baseline_count:
                new_occurrences.append((file, category, count, baseline_count))

    # Full transparent report: every current occurrence with file:line.
    total = 0
    for file, data in sorted(scanned.items()):
        for category, entries in data.items():
            for line_number, matched in entries:
                total += 1
                print(f"{file}:{line_number}: [{category}] {matched}")

    print()
    print(f"Scanned {len(scanned)} gameplay scripts, {total} total occurrences.")
    if unknown_files:
        print("WARN: gameplay scripts missing from the baseline:")
        for file in unknown_files:
            print(f"  - {file} ({counts[file]})")
    if new_occurrences:
        print("WARN: NEW hardcoded team assumptions beyond the baseline:")
        for file, category, count, baseline_count in new_occurrences:
            print(
                f"  - {file}: [{category}] {count} occurrences "
                f"(baseline {baseline_count}, +{count - baseline_count})"
            )
    else:
        print("No new hardcoded team assumptions beyond the baseline.")
    if unknown_files or new_occurrences:
        print(
            "Mode: REPORT (non-blocking). Review the locations above and "
            "refresh the baseline with --update-baseline once they are judged "
            "acceptable."
        )
        return 1 if args.strict else 0
    print("Mode: REPORT (non-blocking).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
