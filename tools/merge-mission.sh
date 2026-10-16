#!/bin/bash
# Kestrel Surgical — mechanical mission merge (agile path).
# Usage: tools/merge-mission.sh <branch> <mission-dir-name>
# Does: clean-tree checks on both sides → merge --no-commit → apply the
# suite registration line from the journal → build. Leaves conflict
# resolution, STATUS entry, and the commit to the supervisor.
# Verification policy (agile): ONE gate run, on merged main, after the
# commit — checking $PIPESTATUS explicitly before any push. A red
# merged gate is reverted with `git revert -m 1 <merge-sha>`.
set -euo pipefail
cd "$(dirname "$0")/.."

BRANCH="${1:?branch required}"
MISSION="${2:?mission dir name}"
JOURNAL=".agents/missions/${MISSION}/journal.md"

[ "$(git status --porcelain | wc -l | tr -d ' ')" -eq 0 ] || { echo "REFUSING: main worktree not clean"; exit 1; }
[ -f "$JOURNAL" ] || { echo "REFUSING: journal not found at $JOURNAL (was the mission committed?)"; exit 1; }

echo "== Merging ${BRANCH}"
if ! git merge "$BRANCH" --no-commit; then
  echo "== CONFLICTS — resolve by hand, then re-run the registration step below:"
  git diff --name-only --diff-filter=U
  exit 2
fi

echo "== Applying suite registration"
REG="$(awk '/Suite registration line/{f=1} f && /SurgeonChecks\.__[a-zA-Z]+CheckSet,/ && !/append|after|journal/ {print $1; exit}' "$JOURNAL")"
if [ -n "$REG" ] && ! grep -q "${REG//,/}" Sources/surgeon-checks/main.swift 2>/dev/null && ! grep -q "$REG" Sources/surgeon-checks/main.swift; then
  LAST="$(grep -E "SurgeonChecks\.__[a-zA-Z]+CheckSet," Sources/surgeon-checks/main.swift | tail -1)"
  python3 - "$LAST" "$REG" <<'EOF'
import sys
anchor, reg = sys.argv[1], sys.argv[2]
p = 'Sources/surgeon-checks/main.swift'
s = open(p).read()
assert anchor in s and reg not in s
s = s.replace(anchor, anchor + '\n        ' + reg, 1)
open(p, 'w').write(s)
print(f"registered {reg}")
EOF
else
  echo "(registration already present or not found — check by hand if this is wrong)"
fi

echo "== Build check"
nice -n 19 swift build -j 2 2>&1 | tail -1
echo "== Next (supervisor): STATUS entry, commit, then ONE gate on merged main:"
echo "   nice -n 19 swift run surgeon-checks; RC=\$?; [ \$RC -eq 0 ] && git push"
