#!/usr/bin/env bash
# tools/run_phase1.sh —— 顺序把 P1-01..P1-06 派给 Codex，每包后由本脚本亲自跑门禁。
# 用法：bash tools/run_phase1.sh [起始包号，默认 01]
# 记录：docs/evidence/PHASE1-LEDGER.md（追加；只在包结束时追加一行）

set -u
ROOT=/c/dsh/gmgf
GODOT="C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"
LOGDIR=/c/dsh/_logs/phase1
LEDGER="$ROOT/docs/evidence/PHASE1-LEDGER.md"
PARENT='C:/dsh/gmgf'
START="${1:-01}"
mkdir -p "$LOGDIR" "$(dirname "$LEDGER")"
[ -f "$LEDGER" ] || printf '| 包 | codex 退出 | 门禁 | SUMMARY | 时间 |\n|---|---|---|---|---|\n' > "$LEDGER"

suite_of() { case "$1" in
  01) echo probe ;; 02) echo assembly ;; 03) echo lifecycle ;;
  04) echo events ;; 05) echo demo ;; 06) echo all ;; esac
}

run_gate() {  # $1=suite ; 返回退出码，SUMMARY 写进 $LOGDIR/gate-<suite>.log
  local suite="$1" log="$LOGDIR/gate-$suite.log" rc
  "$GODOT" --headless --path "$PARENT" --import > "$LOGDIR/import.log" 2>&1
  "$GODOT" --headless --path "$PARENT" -s res://tests/run.gd -- --suite="$suite" > "$log" 2>&1
  rc=$?
  tail -3 "$log" | sed 's/^/    /'
  return $rc
}

for pkg in 01 02 03 04 05 06; do
  [ "$pkg" \< "$START" ] && continue
  sheet="$ROOT/tasks/P1-$pkg.md"
  clog="$LOGDIR/codex-P1-$pkg.log"
  suite="$(suite_of "$pkg")"
  echo "=================== P1-$pkg ($suite) ==================="

  prompt="你是 GMGF 的执行工程师。禁止 git commit。本次只做任务包 P1-$pkg，不要越界做后面的包。

先完整读 C:/dsh/gmgf/docs/PHASE1-CONTRACT.md（铁律与门禁协议，冲突时以它为准），再读任务单原文：

$(cat "$sheet")"

  ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
  crc=$?
  echo "codex exit=$crc  log=$clog"

  if tail -n 30 "$clog" | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止链（重试时间见日志）"
    printf '| P1-%s | %s | QUOTA | - | %s |\n' "$pkg" "$crc" "$(date '+%F %T')" >> "$LEDGER"
    exit 90
  fi

  run_gate "$suite"; grc=$?
  summ=$(grep -h "^SUMMARY " "$LOGDIR/gate-$suite.log" | tail -1)
  printf '| P1-%s | %s | exit=%s | %s | %s |\n' "$pkg" "$crc" "$grc" "${summ:-无 SUMMARY}" "$(date '+%F %T')" >> "$LEDGER"
  echo "gate exit=$grc  $summ"

  if [ $grc -ne 0 ] || [ "$crc" -ne 0 ]; then
    echo "P1-$pkg 门禁未过，停止链（后续包依赖它）"
    exit 1
  fi
  if echo "$summ" | grep -q "fail=0" || [ -z "$summ" ]; then :; else
    echo "P1-$pkg 有失败断言，停止链"; exit 1
  fi
done
echo "PHASE1 全部通过"
