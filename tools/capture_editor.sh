#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
project=$(pwd -W 2>/dev/null || pwd -P)
godot="${GODOT_BIN:-C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe}"
target="docs/evidence/editor"
mkdir -p -- "$target"

staging=$(mktemp -d "$target/.capture.XXXXXX")
log="$staging/godot.log"
names=(baseline.png assembly.png validation.png)
cleanup() {
  for filename in "${names[@]}"; do
    rm -f -- "$staging/$filename"
  done
  rm -f -- "$log"
  rmdir -- "$staging"
}
trap cleanup EXIT
status=0
MSYS2_ARG_CONV_EXCL='*' "$godot" --path "$project" --rendering-driver opengl3 \
  --resolution 1280x720 --position 0,0 --quit-after 900 res://examples/editor_preview/main.tscn \
  -- "--capture-dir=$project/$staging" >"$log" 2>&1 || status=$?
cat -- "$log"
printf 'EDITOR_CAPTURE exit=%s\n' "$status"
if (( status != 0 )); then
  exit "$status"
fi
if grep -Fq 'SCRIPT ERROR' "$log" || ! grep -Eq '^EDITOR_WINDOW display=[^ ]+ driver=opengl3' "$log"; then
  exit 1
fi
declare -A seen=()
for filename in "${names[@]}"; do
  grep -Fq "EDITOR_CAPTURE saved=$filename size=" "$log"
  checksum=$(sha256sum -- "$staging/$filename")
  hash=${checksum%% *}
  if [[ ${seen[$hash]+found} ]]; then
    printf 'Duplicate screenshot: %s matches %s\n' "$filename" "${seen[$hash]}" >&2
    exit 1
  fi
  seen[$hash]=$filename
done
for filename in "${names[@]}"; do
  mv -- "$staging/$filename" "$target/$filename"
  sha256sum -- "$target/$filename"
done
