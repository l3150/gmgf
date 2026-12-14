#!/usr/bin/env bash
# 一键门禁：导入 → 自检探针（必须判红）→ 各套件独立判据。
#
# 18th R18-01：不再直接相信 runner 自报的 `SUMMARY ... fail=0`。每个套件跑完都把
# **原始日志**交给 tools/governance/gate_check.py，由它独立统计 `^PASS `/`^FAIL ` 行、
# 校验 SUMMARY 唯一性与位置、核验套件覆盖与每套件下限。SUMMARY 与退出码只作为被核对
# 的一方，不作为判据来源。
#
# 用法：
#   bash tools/gate.sh                 # 全量（all + compat）
#   bash tools/gate.sh all compat      # 只跑指定套件
#   GODOT_BIN=/path/to/godot bash tools/gate.sh
#   GATE_SKIP_CANARY=1 bash tools/gate.sh   # 跳过探针（仅用于故障定位，CI 不要用）
set -u

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
case "$(uname -s 2>/dev/null || echo unknown)" in
  MINGW*|MSYS*|CYGWIN*) ROOT="$(cd -- "$HERE/.." && pwd -W)" ;;
  *)                    ROOT="$(cd -- "$HERE/.." && pwd)" ;;
esac

GODOT_BIN="${GODOT_BIN:-C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe}"
if [ "$#" -gt 0 ]; then SUITES="$*"; else SUITES="all compat"; fi
# 六轮复审 P1-2：识别（grep ' all '）与执行（for suite in $SUITES）必须用同一份分词。
# 参数里混进 Tab 时，前者认不出 all 而后者照跑，自检就被整段跳过。这里先按 shell 空白
# 归一成单空格，并对未知套件名直接判红——不再让「多一个空白」改变执行的检查步骤。
SUITES="$(printf '%s' "$SUITES" | tr -s '[:space:]' ' ' | sed -e 's/^ *//' -e 's/ *$//')"
# 七轮复审 P1-2：显式空参数（`''` 或纯空白）归一后是空串，循环零次、初值即成功 → `GATE OK`。
# 七轮复审 P1-3：`for suite in $SUITES` 未加引号会做文件名展开——调用目录里有名为 all 的
# 文件时，`a[l]l` 会被展开成 all 照跑，而字符串识别认不出它，自检被跳过。
# 两处一起修：只分词一次（bash 数组），之后一律加引号遍历；空集与未知套件名直接拒绝。
read -r -a SUITE_ARR <<< "$SUITES"
if [ "${#SUITE_ARR[@]}" -eq 0 ]; then
  echo "[gate] 套件参数为空：显式空参数不等于使用默认套件" >&2
  exit 64
fi
for _s in "${SUITE_ARR[@]}"; do
  case "$_s" in
    all|compat|gov) ;;
    *) echo "[gate] 未知套件名：$_s（只接受 all / compat / gov）" >&2; exit 64 ;;
  esac
done

# gov 载体（治理套件）不走 Godot，需要 Python；与 all/compat 同一个 SUMMARY 协议。
# 用数组而不是字符串：解释器路径带空格（C:/Program Files/...）时字符串会被拆开。
pick_python() {
  if [ -n "${PYTHON:-}" ]; then PY_ARR=("$PYTHON"); return; fi
  if command -v py >/dev/null 2>&1; then PY_ARR=(py -3.12); return; fi
  if command -v python3 >/dev/null 2>&1; then PY_ARR=(python3); return; fi
  PY_ARR=(python)
}
pick_python

EXPECT="$ROOT/tools/governance/gate_expectations.json"
# Python（原生 Windows 程序）读不了 MSYS 的 /tmp/x：日志目录必须给原生路径。
mk_tmp() {
  local d
  d="$(mktemp -d 2>/dev/null || true)"
  if [ -z "$d" ]; then mkdir -p "$ROOT/.gate-logs" && d="$ROOT/.gate-logs"; fi
  case "$(uname -s 2>/dev/null || echo unknown)" in
    MINGW*|MSYS*|CYGWIN*) ( cd -- "$d" && pwd -W ) ;;
    *)                    printf '%s\n' "$d" ;;
  esac
}
LOGDIR="$(mk_tmp)"
trap 'rm -rf "$LOGDIR" 2>/dev/null || true' EXIT

echo "root   = $ROOT"
echo "engine = $GODOT_BIN"
"$GODOT_BIN" --version 2>/dev/null | tail -1

echo "[import] ..."
if ! "$GODOT_BIN" --headless --path "$ROOT" --import > /dev/null 2>&1; then
  echo "[import] 失败" >&2
  exit 1
fi
echo "[import] exit=0"

# 跑一个套件，原始输出落盘，返回引擎退出码。
run_suite_capture() {
  local suite="$1" log="$2"
  if [ "$suite" = "gov" ]; then
    ( cd "$ROOT" && PYTHONDONTWRITEBYTECODE=1 "${PY_ARR[@]}" tools/governance/run_gov.py ) > "$log" 2>&1
  else
    "$GODOT_BIN" --headless --path "$ROOT" -s res://tests/run.gd -- "--suite=$suite" > "$log" 2>&1
  fi
}

gate_exit=0

# --- 自检探针：故意失败的套件必须判红 -------------------------------------------
# 判据能判红的唯一证据是它曾经判红。探针全绿说明判据被绕过或探针被删。
# 只守 Godot 载体：gov 是 Python，不受「测试体内伪造输出」影响；只跑 gov 的
# Feature 立项不该为此多付一次引擎启动。
if [ "${GATE_SKIP_CANARY:-0}" != "1" ] && printf ' %s ' "$SUITES" | grep -q ' all '; then
  echo "[canary] failcheck 必须判红 ..."
  run_suite_capture failcheck "$LOGDIR/canary.log"
  canary_code=$?
  if ! "${PY_ARR[@]}" "$ROOT/tools/governance/gate_check.py" \
        --log "$LOGDIR/canary.log" --suite failcheck --exit "$canary_code" --expect-fail; then
    gate_exit=1
  fi
fi

ran_suites=0
for suite in "${SUITE_ARR[@]}"; do
  log="$LOGDIR/$suite.log"
  run_suite_capture "$suite" "$log"
  code=$?

  line="$(grep -E '^(\[gov\] )?SUMMARY suite=' "$log" | tail -1 || true)"
  if [ -z "$line" ]; then
    echo "[$suite] exit=$code 没有 SUMMARY（崩溃或未注册套件）" >&2
    tail -20 "$log" >&2 || true
    gate_exit=1
    continue
  fi
  echo "[$suite] exit=$code $line"
  if [ "$suite" = "gov" ]; then
    # 明细行（标识/用例数/断言数/模块）必须流回 stdout：冻结基线与证据都从这些行取值。
    grep -E '^\[gov\] (TESTID|CASES|ASSERTS|EXECASSERTS|EMPTYASSERT|MODULE) ' "$log" || true
  fi

  if ! "${PY_ARR[@]}" "$ROOT/tools/governance/gate_check.py" \
        --log "$log" --suite "$suite" --exit "$code" --expect "$EXPECT"; then
    gate_exit=1
    # 判据失败时把真正的失败行打出来，否则 CI 上只看到一个数字，没法修。
    grep -E '^FAIL ' "$log" | head -20 >&2 || true
    grep -E 'SCRIPT ERROR|Parse Error|Cannot open|Invalid' "$log" | head -10 >&2 || true
  fi

  if [ "$code" -ne 0 ]; then gate_exit=1; fi
  ran_suites=$((ran_suites + 1))
done

# 七轮复审 P1-2 的另一半：没有真的跑过任何套件时不能说成功（空集/全被跳过）。
if [ "${ran_suites:-0}" -eq 0 ]; then
  echo "[gate] 没有执行任何套件，不能判定通过" >&2
  exit 64
fi

if [ "$gate_exit" -eq 0 ]; then echo "GATE OK"; else echo "GATE FAILED" >&2; fi
exit "$gate_exit"
