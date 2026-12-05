#!/usr/bin/env bash
# 一键门禁：导入 → 全量 all → 兼容 compat。任何一步 fail>0 或非零退出即整体失败。
# 用法：
#   bash tools/gate.sh            # 全量
#   bash tools/gate.sh all compat # 只跑指定套件
#   GODOT_BIN=/path/to/godot bash tools/gate.sh
set -u

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
case "$(uname -s 2>/dev/null || echo unknown)" in
  MINGW*|MSYS*|CYGWIN*) ROOT="$(cd -- "$HERE/.." && pwd -W)" ;;
  *)                    ROOT="$(cd -- "$HERE/.." && pwd)" ;;
esac

GODOT_BIN="${GODOT_BIN:-C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe}"
if [ "$#" -gt 0 ]; then SUITES="$*"; else SUITES="all compat"; fi

echo "root   = $ROOT"
echo "engine = $GODOT_BIN"
"$GODOT_BIN" --version 2>/dev/null | tail -1

echo "[import] ..."
if ! "$GODOT_BIN" --headless --path "$ROOT" --import > /dev/null 2>&1; then
  echo "[import] 失败" >&2
  exit 1
fi
echo "[import] exit=0"

gate_exit=0
for suite in $SUITES; do
  out="$("$GODOT_BIN" --headless --path "$ROOT" -s res://tests/run.gd -- "--suite=$suite" 2>&1)"
  code=$?
  line="$(printf '%s\n' "$out" | grep '^SUMMARY' | tail -1)"
  if [ -z "$line" ]; then
    echo "[$suite] exit=$code 没有 SUMMARY（崩溃或未注册套件）" >&2
    printf '%s\n' "$out" | tail -20 >&2
    gate_exit=1
    continue
  fi
  echo "[$suite] exit=$code $line"
  case "$line" in
    *"fail=0"*) ;;
    *)
      gate_exit=1
      # 失败时把真正的失败行打出来，否则 CI 上只看到一个数字，没法修。
      printf '%s\n' "$out" | grep -E '^FAIL' | head -20 >&2
      printf '%s\n' "$out" | grep -E 'SCRIPT ERROR|Parse Error|Cannot open|Invalid' | head -10 >&2
      ;;
  esac
  if [ "$code" -ne 0 ]; then gate_exit=1; fi
done

if [ "$gate_exit" -eq 0 ]; then echo "GATE OK"; else echo "GATE FAILED" >&2; fi
exit "$gate_exit"
