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

# gov 载体（治理套件）不走 Godot，需要 Python；与 all/compat 同一个 SUMMARY 协议。
# 用数组而不是字符串：解释器路径带空格（C:/Program Files/...）时字符串会被拆开。
pick_python() {
  if [ -n "${PYTHON:-}" ]; then PY_ARR=("$PYTHON"); return; fi
  if command -v py >/dev/null 2>&1; then PY_ARR=(py -3.12); return; fi
  if command -v python3 >/dev/null 2>&1; then PY_ARR=(python3); return; fi
  PY_ARR=(python)
}
pick_python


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
  if [ "$suite" = "gov" ]; then
    # 治理套件：Python 跑分器，输出同样的 SUMMARY suite=gov 行；skip/零断言即失败。
    out="$(cd "$ROOT" && PYTHONDONTWRITEBYTECODE=1 "${PY_ARR[@]}" tools/governance/run_gov.py 2>&1)"
    code=$?
  else
    out="$("$GODOT_BIN" --headless --path "$ROOT" -s res://tests/run.gd -- "--suite=$suite" 2>&1)"
    code=$?
  fi
  line="$(printf '%s\n' "$out" | grep 'SUMMARY suite=' | tail -1)"
  if [ -z "$line" ]; then
    echo "[$suite] exit=$code 没有 SUMMARY（崩溃或未注册套件）" >&2
    printf '%s\n' "$out" | tail -20 >&2
    gate_exit=1
    continue
  fi
  echo "[$suite] exit=$code $line"
  if [ "$suite" = "gov" ]; then
    # 明细行（标识/用例数/断言数/模块）必须流回 stdout：冻结基线与证据都从这些行取值。
    printf '%s\n' "$out" | grep -E '^\[gov\] (TESTID|CASES|ASSERTS|EXECASSERTS|EMPTYASSERT|MODULE) ' || true
  fi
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
