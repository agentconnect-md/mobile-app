#!/usr/bin/env bash
# Refreshes the Computer viewer test vectors from agentconnect at a commit and records their sha256 in SOURCE.json.
# Usage: scripts/viewer-vectors.sh <agentconnect commit>
set -euo pipefail
commit="${1:?usage: scripts/viewer-vectors.sh <agentconnect commit>}"
dir="$(cd "$(dirname "$0")/.." && pwd)/test/vectors/computer-viewer"
base="https://raw.githubusercontent.com/agentconnect-md/agentconnect/${commit}/packages/protocol/test-vectors/computer-viewer"
files=(relay-base.json renewal.json ladder.json browser-frame-chunks.json)
entries=()
for f in "${files[@]}"; do
  curl -fsSL "$base/$f" -o "$dir/$f"
  entries+=("    \"$f\": \"$(sha256sum "$dir/$f" | cut -d' ' -f1)\"")
done
{
  printf '{\n  "repo": "agentconnect-md/agentconnect",\n  "path": "packages/protocol/test-vectors/computer-viewer",\n'
  printf '  "commit": "%s",\n  "files": {\n' "$commit"
  (IFS=$'\n'; printf '%s' "${entries[*]}" | sed '$!s/$/,/'); printf '\n  }\n}\n'
} >"$dir/SOURCE.json"
echo "vectors at $commit"
