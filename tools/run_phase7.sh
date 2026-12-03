#!/usr/bin/env bash
# tools/run_phase7.sh —— 顺序把 P7-01..P7-03 派给 Codex，每包后由本脚本亲自跑门禁。
# 用法：bash tools/run_phase7.sh [起始包号，默认 01]
set -u
ROOT=/c/dsh/gmgf
GODOT="C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"
LOGDIR=/c/dsh/_logs/phase7
LEDGER="$ROOT/docs/evidence/PHASE7-LEDGER.md"
PARENT='C:/dsh/gmgf'
START="${1:-01}"
mkdir -p "$LOGDIR" "$(dirname "$LEDGER")" "$ROOT/docs/evidence/bench" "$ROOT/docs/evidence/visual"
[ -f "$LEDGER" ] || printf '| 包 | codex 退出 | 门禁 | SUMMARY(suite) | SUMMARY(all) | 时间 |\n|---|---|---|---|---|---|\n' > "$LEDGER"

suite_of() { case "$1" in 01) echo bench ;; 02) echo inspector ;; 03) echo integration7 ;; esac; }
min_of()   { case "$1" in 01) echo 22 ;; 02) echo 40 ;; 03) echo 25 ;; esac; }
allmin_of(){ case "$1" in 01) echo 1648 ;; 02) echo 1688 ;; 03) echo 1713 ;; esac; }

num() { sed -n "s/.*$1=\\([0-9]*\\).*/\\1/p" | tail -1; }

run_suite() {
  local suite="$1"
  local log="$LOGDIR/gate-$suite.log"
  checked_logs["$log"]=1
  "$GODOT" --headless --path "$PARENT" -s res://tests/run.gd -- --suite="$suite" > "$log" 2>&1
  SET_EXIT=$?
  SUMM=$(grep -h "^SUMMARY " "$log" | tail -1)
  [ -n "$SUMM" ] && echo "    $SUMM"
}

check() {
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

declare -A checked_logs=()
for pkg in 01 02 03; do
  [ "$pkg" \< "$START" ] && continue
  sheet="$ROOT/tasks/P7-$pkg.md"
  clog="$LOGDIR/codex-P7-$pkg.log"
  suite="$(suite_of "$pkg")"
  echo "=================== P7-$pkg ($suite) ==================="

  prompt="你是 GMGF 的执行工程师。禁止 git commit。本次只做任务包 P7-$pkg，不要越界做后面的包。

先完整读 C:/dsh/gmgf/docs/PHASE1-CONTRACT.md、PHASE2-CONTRACT.md、PHASE3-CONTRACT.md、PHASE4-CONTRACT.md、PHASE5-CONTRACT.md、PHASE6-CONTRACT.md、PHASE7-CONTRACT.md（铁律，冲突以 PHASE7 为准），再读任务单原文：

$(cat "$sheet")"

  ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
  crc=$?
  echo "codex exit=$crc  log=$clog"

  if tail -n 30 "$clog" | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止链"
    printf '| P7-%s | %s | QUOTA | - | - | %s |\n' "$pkg" "$crc" "$(date '+%F %T')" >> "$LEDGER"
    exit 90
  fi

  gate_ok=1
  checked_logs=()
  check "$suite" "$(min_of "$pkg")" || gate_ok=0
  ssumm="$SUMM"

  if ! check all "$(allmin_of "$pkg")"; then
    echo "  [all 红] 复跑一次以排除并发瞬时失败"
    asumm="首次红（$SUMM）"
    check all "$(allmin_of "$pkg")" || gate_ok=0
    asumm="$asumm -> 复跑 $SUMM"
  else
    asumm="$SUMM"
  fi

  if [ "$pkg" = "01" ]; then
    # 11 项基准必须齐全
    bench_json="$ROOT/docs/evidence/bench/latest.json"
    if [ -f "$bench_json" ]; then
      cnt=$(grep -o '"name"' "$bench_json" | wc -l)
      echo "    基准项数=$cnt"
      [ "$cnt" -ge 11 ] || { echo "  [红] 基准项不足 11：$cnt"; gate_ok=0; }
    else
      echo "  [红] 缺 docs/evidence/bench/latest.json"; gate_ok=0
    fi
  fi

  if [ "$pkg" = "03" ]; then
    check compat 10 || gate_ok=0
    imgs="$ROOT/docs/evidence/visual"
    if ls "$imgs"/idle.png "$imgs"/move.png "$imgs"/hit.png "$imgs"/inspector.png >/dev/null 2>&1; then
      hashes=$(cd "$imgs" && sha256sum idle.png move.png hit.png inspector.png | awk '{print $1}' | sort -u | wc -l)
      minsize=$(cd "$imgs" && stat -c %s idle.png move.png hit.png inspector.png | sort -n | head -1)
      echo "    截图：4 张，去重哈希 $hashes，最小字节 $minsize"
      [ "$hashes" -eq 4 ] || { echo "  [红] 截图有重复（哈希去重=$hashes）"; gate_ok=0; }
      [ "$minsize" -gt 1000 ] || { echo "  [红] 截图过小（$minsize 字节）"; gate_ok=0; }
    else
      echo "  [红] 缺截图文件（需要 4 张）"; gate_ok=0
    fi
  fi

  printf '| P7-%s | %s | exit=%s | %s | %s | %s |\n' "$pkg" "$crc" "$([ $gate_ok -eq 1 ] && echo 0 || echo 1)" "${ssumm:-无}" "${asumm:-无}" "$(date '+%F %T')" >> "$LEDGER"
  grep -hE "^SUMMARY" "${!checked_logs[@]}"

  if [ $gate_ok -ne 1 ] || [ "$crc" -ne 0 ]; then
    echo "P7-$pkg 门禁未过，停止链（后续包依赖它）"; exit 1
  fi
done
echo "PHASE7 全部通过"
