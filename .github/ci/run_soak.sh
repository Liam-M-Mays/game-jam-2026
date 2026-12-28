#!/usr/bin/env bash
# Soak test. LOCAL ONLY: CI does not run it.
# Opens the game in a window with a dev scenario (5,000 meeples by default), lets it run for a few minutes, and
# fails if Godot prints any error or warning before the run ends. Leaks Godot reports while it shuts down are left out.
#
#   GODOT="/path/to/Godot" bash .github/ci/run_soak.sh [scenario] [minutes]
#
# The scenarios are listed in assets/Scripts/Dev/dev_scenarios.gd, or by typing scenario in the game's dev console.
# It needs a debug build of the game: the editor's Godot, not an exported game.
set -uo pipefail

GODOT="${GODOT:-godot}"
SCENARIO="${1:-meeples5000}"
MINUTES="${2:-3}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
LOG="${SOAK_LOG:-${TMPDIR:-/tmp}/mighty-meeple-soak.log}"
# Room for making the world and adding the meeples, on top of the soak itself.
LIMIT=$((MINUTES * 60 + 180))

cd "$ROOT" || exit 2
if [ ! -d "$ROOT/.godot/imported" ]; then
  echo "First import (twice, as a fresh clone needs)."
  "$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1
  "$GODOT" --headless --path "$ROOT" --import >/dev/null 2>&1
fi

echo "Soak: $SCENARIO for $MINUTES min, in a window. Log: $LOG"
"$GODOT" --path "$ROOT" --rendering-driver opengl3 -- "--scenario=$SCENARIO" "--soak-minutes=$MINUTES" >"$LOG" 2>&1 &
PID=$!
WAITED=0
while kill -0 "$PID" 2>/dev/null; do
  if [ "$WAITED" -ge "$LIMIT" ]; then
    kill "$PID" 2>/dev/null
    echo "FAIL: the game did not quit within $LIMIT s. It may have hung."
    exit 1
  fi
  sleep 5
  WAITED=$((WAITED + 5))
done

# Everything up to the line that ends the soak, without colour codes. What follows is Godot shutting down.
RUN="$(sed 's/\x1b\[[0-9;]*m//g' "$LOG" | awk '{print} /^Soak done/{exit}')"
grep -E "^(Dev scenario|Soak)" <<<"$RUN" | sed 's/^/    /'

STATUS=0
if ! grep -q "^Dev scenario $SCENARIO" <<<"$RUN"; then
  echo "FAIL: the scenario was not built. Is \"$SCENARIO\" a scenario's name?"
  STATUS=1
fi
if ! grep -q "^Soak done" <<<"$RUN"; then
  echo "FAIL: the soak did not finish. The game quit or crashed first."
  STATUS=1
fi
# Leak reports come from Godot shutting down, also when the game quits early. checks.py leaves them out too.
PROBLEMS="$(grep -E "^(ERROR|SCRIPT ERROR|WARNING|USER ERROR|USER WARNING):|Parse Error" <<<"$RUN" \
  | grep -v -E "leaked|still in use at exit|RID allocations of type|were never freed")"
if [ -n "$PROBLEMS" ]; then
  echo "FAIL: Godot printed errors or warnings during the soak:"
  sed 's/^/    /' <<<"$PROBLEMS" | head -40
  STATUS=1
fi
if [ "$STATUS" -eq 0 ]; then
  echo "PASS: no errors or warnings in $MINUTES min with $SCENARIO."
fi
exit "$STATUS"
