#!/usr/bin/env bash
# tools/run_phase2.sh —— 顺序把 P2-01..P2-04 派给 Codex，每包后由本脚本亲自跑门禁。
# 用法：bash tools/run_phase2.sh [起始包号，默认 01]
# 记录：docs/evidence/PHASE2-LEDGER.md（追加；只在包结束时追加一行）
set -u
ROOT=/c/dsh/gmgf
GODOT="C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"
LOGDIR=/c/dsh/_logs/phase2
LEDGER="$ROOT/docs/evidence/PHASE2-LEDGER.md"
PARENT='C:/dsh/gmgf'
START="${1:-01}"
mkdir -p "$LOGDIR" "$(dirname "$LEDGER")"
[ -f "$LEDGER" ] || printf '| 包 | codex 退出 | 门禁 | SUMMARY(suite) | SUMMARY(all) | 时间 |\n|---|---|---|---|---|---|\n' > "$LEDGER"

suite_of() { case "$1" in 01) echo schema ;; 02) echo data ;; 03) echo save ;; 04) echo integration2 ;; esac; }
min_of()   { case "$1" in 01) echo 30 ;; 02) echo 30 ;; 03) echo 35 ;; 04) echo 20 ;; esac; }
allmin_of(){ case "$1" in 01) echo 360 ;; 02) echo 390 ;; 03) echo 425 ;; 04) echo 445 ;; esac; }

num() { sed -n "s/.*$1=\\([0-9]*\\).*/\\1/p" | tail -1; }

run_suite() {  # $1=suite ; 设置 SUMM、SET_EXIT
  local suite="$1" log="$LOGDIR/gate-$suite.log"
  "$GODOT" --headless --path "$PARENT" -s res://tests/run.gd -- --suite="$suite" > "$log" 2>&1
  SET_EXIT=$?
  SUMM=$(grep -h "^SUMMARY " "$log" | tail -1)
  [ -n "$SUMM" ] && echo "    $SUMM"
}

check() {  # $1=suite $2=最小 pass ; 返回非 0 即红
  local suite="$1" need="$2" pass fail
  run_suite "$suite"
  pass=$(echo "$SUMM" | num pass); fail=$(echo "$SUMM" | num fail)
  pass=${pass:-0}; fail=${fail:-1}
  if [ "$SET_EXIT" -ne 0 ] || [ "$fail" -ne 0 ]; then
    echo "  [红] suite=$suite exit=$SET_EXIT fail=$fail"; return 1
  fi
  if [ "$pass" -lt "$need" ]; then
    echo "  [红] suite=$suite 断言数缩水：pass=$pass < 门槛 $need"; return 1
  fi
  return 0
}

"$GODOT" --headless --path "$PARENT" --import > "$LOGDIR/import.log" 2>&1
echo "import exit=$?"

for pkg in 01 02 03 04; do
  [ "$pkg" \< "$START" ] && continue
  sheet="$ROOT/tasks/P2-$pkg.md"
  clog="$LOGDIR/codex-P2-$pkg.log"
  suite="$(suite_of "$pkg")"
  echo "=================== P2-$pkg ($suite) ==================="

  prompt="你是 GMGF 的执行工程师。禁止 git commit。本次只做任务包 P2-$pkg，不要越界做后面的包。

先完整读 C:/dsh/gmgf/docs/PHASE1-CONTRACT.md 与 C:/dsh/gmgf/docs/PHASE2-CONTRACT.md（铁律，冲突以 PHASE2 为准），再读任务单原文：

$(cat "$sheet")"

  ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
  crc=$?
  echo "codex exit=$crc  log=$clog"

  if tail -n 30 "$clog" | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止链"
    printf '| P2-%s | %s | QUOTA | - | - | %s |\n' "$pkg" "$crc" "$(date '+%F %T')" >> "$LEDGER"
    exit 90
  fi

  gate_ok=1
  check "$suite" "$(min_of "$pkg")" || gate_ok=0
  ssumm="$SUMM"
  check all "$(allmin_of "$pkg")"  || gate_ok=0
  asumm="$SUMM"
  if [ "$pkg" = "04" ]; then check compat 10 || gate_ok=0; fi

  printf '| P2-%s | %s | exit=%s | %s | %s | %s |\n' "$pkg" "$crc" "$([ $gate_ok -eq 1 ] && echo 0 || echo 1)" "${ssumm:-无}" "${asumm:-无}" "$(date '+%F %T')" >> "$LEDGER"
  grep -E "^SUMMARY|SCRIPT ERROR|Parse Error" "$LOGDIR"/gate-*.log | tail -5

  if [ $gate_ok -ne 1 ] || [ "$crc" -ne 0 ]; then
    echo "P2-$pkg 门禁未过，停止链（后续包依赖它）"; exit 1
  fi
done
echo "PHASE2 全部通过"
