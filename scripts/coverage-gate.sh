#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

missing_newline=()
while IFS= read -r -d '' file; do
  if [[ -s "$file" ]] && [[ -n "$(tail -c1 "$file")" ]]; then
    missing_newline+=("$file")
  fi
done < <(find Sources Tests Example -name '*.swift' -print0 2>/dev/null)

if ((${#missing_newline[@]} > 0)); then
  echo "coverage-gate: ${#missing_newline[@]} Swift file(s) missing a trailing newline"
  printf '  %s\n' "${missing_newline[@]}"
  exit 1
fi

swift test --enable-code-coverage -q

codecov_path="$(swift test --show-codecov-path)"
PROFDATA="$(dirname "$codecov_path")/default.profdata"
BIN_DIR="$(swift build --show-bin-path)"
BIN="$(find "$BIN_DIR" -type f \( \
  -path '*/SnappyStoragePackageTests.xctest/Contents/MacOS/SnappyStoragePackageTests' \
  -o -path '*/SnappyStorageTests.xctest/Contents/MacOS/SnappyStorageTests' \
  \) 2>/dev/null | head -1)"

if [[ ! -f "$PROFDATA" || -z "$BIN" ]]; then
  echo "coverage-gate: missing profdata or test binary under .build"
  echo "  profdata: $PROFDATA"
  echo "  bin dir: $BIN_DIR"
  exit 1
fi

python3 - "$BIN" "$PROFDATA" <<'PY'
import json, subprocess, sys

bin_path, profdata = sys.argv[1], sys.argv[2]
export = subprocess.check_output(
    ["xcrun", "llvm-cov", "export", bin_path, "-instr-profile", profdata],
    text=True,
)
data = json.loads(export)
total = covered = 0
for entry in data["data"][0]["files"]:
    fn = entry["filename"]
    if "/Sources/SnappyStorage/" not in fn:
        continue
    lines = entry["summary"]["lines"]
    total += lines["count"]
    covered += lines["covered"]
if total == 0:
    print("coverage-gate: no SnappyStorage source lines in report")
    sys.exit(1)
pct = 100.0 * covered / total
print(f"SnappyStorage line coverage: {pct:.4f}% ({covered}/{total})")
if covered != total:
    sys.exit(1)
PY
