#!/bin/sh
# Lists XpieUI-Core commits on its main branch since the one recorded in docs/CORE-SYNC.md.
# Exit 0: there are new commits (listed). Exit 1: core unchanged. Exit 2: core repo or marker missing.
# Core repo: $XPIEUI_CORE, or XpieUI-Core next to this repo.
here=$(cd "$(dirname "$0")/.." && pwd)
core=${XPIEUI_CORE:-$here/../XpieUI-Core}
[ -d "$core/.git" ] || { echo "XpieUI-Core not found at $core"; exit 2; }
last=$(sed -n 's/^Last reviewed core commit: `\([0-9a-f]*\)`.*/\1/p' "$here/docs/CORE-SYNC.md")
[ -n "$last" ] || { echo "No 'Last reviewed core commit' in docs/CORE-SYNC.md"; exit 2; }
git -C "$core" fetch -q origin main 2>/dev/null || echo "(could not fetch; using the local copy)"
new=$(git -C "$core" log --oneline "$last..origin/main")
if [ -z "$new" ]; then
	echo "XpieUI-Core main unchanged since $last."
	exit 1
fi
echo "XpieUI-Core main since $last:"
echo "$new"
echo
echo "Changed files:"
git -C "$core" diff --stat "$last" origin/main
exit 0
