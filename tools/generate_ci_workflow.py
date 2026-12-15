#!/usr/bin/env python3
# Phase 21: regenerate .github/workflows/modifier-manager-tests.yml so it runs
# EVERY test file on disk (the old workflow listed 44 of 52 and silently
# skipped the enemy parity, orders, leadership and matrix suites). Steps are
# generated from the tests/ directory so future tests are never forgotten:
# the file carries an explicit BEGIN/END marker block the generator rewrites.
import os, re

# Resolve the repository root from this script's own location so the
# generator works in any checkout, not just one hardcoded path.
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WF = os.path.join(ROOT, ".github/workflows/modifier-manager-tests.yml")
SLOW_FLAGS = {"test_bot_vs_bot_matrix", "test_bot_vs_bot_soak", "test_debug_mode"}

tests = sorted(
    f for f in os.listdir(os.path.join(ROOT, "tests"))
    if f.startswith("test_") and f.endswith(".gd")
)

lines = []
lines.append("# NOTE: the 'Generated test steps' block below is maintained by")
lines.append("# tools/generate_ci_workflow.py - every tests/test_*.gd on disk gets")
lines.append("# exactly one step, in alphabetical order. Slow engine-paced battles get")
lines.append("# --fixed-fps 60; fixed-step harness tests drive their own time and do")
lines.append("# not need it.")
lines.append("name: Modifier Manager Tests")
lines.append("")
lines.append("concurrency:")
lines.append("  group: modifier-manager-tests-${{ github.ref }}")
lines.append("  cancel-in-progress: true")
lines.append("")
lines.append("on:")
lines.append("  workflow_dispatch:")
lines.append("  push:")
# pvp runs the SAME suite: the LAN multiplayer foundation and the ten PvP
# repair areas are validated on every push to the pvp branch (scripts/,
# tests/, tools/ and workflow edits all trigger it).
lines.append("    branches: [main, soldier-expansion-batch-1, soldier-combat-bonuses, siege-ram-tower-expansion, general-recruitment-phase-1, tactics-system-foundation, enemy-ai-parity, pvp]")
lines.append("    paths:")
lines.append('      - ".github/workflows/modifier-manager-tests.yml"')
lines.append('      - "scripts/**"')
lines.append('      - "tests/**"')
lines.append('      - "tools/**"')
lines.append('      - "resources/**"')
lines.append('      - "scenes/**"')
lines.append('      - "project.godot"')
lines.append("  pull_request:")
lines.append("    branches: [main]")
lines.append("")
lines.append("permissions:")
lines.append("  contents: read")
lines.append("")
lines.append("jobs:")
lines.append("  modifier-manager-tests:")
lines.append("    runs-on: ubuntu-latest")
lines.append("    steps:")
lines.append("      - name: Checkout repository")
lines.append("        uses: actions/checkout@v4")
lines.append("")
lines.append("      - name: Install Godot 4.3")
lines.append("        run: |")
lines.append("          wget -q https://github.com/godotengine/godot/releases/download/4.3-stable/Godot_v4.3-stable_linux.x86_64.zip -O godot.zip")
lines.append("          unzip -q godot.zip")
lines.append("          sudo mv Godot_v4.3-stable_linux.x86_64 /usr/local/bin/godot")
lines.append("          sudo chmod +x /usr/local/bin/godot")
lines.append("          godot --version")
lines.append("")
lines.append("      - name: Import Godot project resources")
lines.append("        run: godot --headless --editor --path . --quit")
lines.append("")
lines.append("      # === BEGIN Generated test steps ===")
for test in tests:
    name = test[:-3]
    slow = name in SLOW_FLAGS
    lines.append("      - name: Run %s" % name)
    if slow:
        lines.append("        run: godot --headless --path . --fixed-fps 60 --script tests/%s" % test)
    else:
        lines.append("        run: godot --headless --path . --script tests/%s" % test)
lines.append("      # === END Generated test steps ===")
lines.append("")
lines.append("# The workflow validates every test on disk: the 16 tactic definitions and")
lines.append("# formations, modifier/unit/blacksmith integration, generals and leadership,")
lines.append("# enemy AI parity/economy/orders/tactics, the bot-vs-bot matrix and the")
lines.append("# seed-1337 soak match, the volley-focus sustained-fire suite, the phase")
lines.append("# 17 map/terrain/landmark suite, the phase 18 quality suite (determinism,")
lines.append("# economy delta audit, chaos resilience, battle properties, behavioral")
lines.append("# fingerprint), the phase 19 performance benchmark and Monte Carlo smoke,")
lines.append("# the phase 20 power-bar/battle-flow interface, the drag box-selection")
lines.append("# suite (tap preservation, targeting-mode guards, HUD zones, touch/pan")
lines.append("# split), the Defend Position zone-command suite and the Protect")
lines.append("# Building guard suite (four-side ring, footprint-adaptive square,")
lines.append("# building-destruction cancellation, camera anchoring), and the LAN")
lines.append("# multiplayer suites (session handshake, validated commands, world")
lines.append("# replication, fog privacy, PvE regression, team parity, fog")
lines.append("# performance) plus the PvP repair suites (equal starts, tactical")
lines.append("# separation, client authority, replication completeness, feedback).")

open(WF, "w", encoding="utf-8").write("\n".join(lines) + "\n")
print("workflow regenerated with %d test steps" % len(tests))
