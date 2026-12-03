#!/usr/bin/env bash
# tools/run_phase8.sh —— 顺序把 P8-01..P8-05 派给 Codex，每包后由本脚本亲自跑门禁。
# 用法：bash tools/run_phase8.sh [起始包号，默认 01]
set -u
ROOT=/c/dsh/gmgf
GODOT="C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"
LOGDIR=/c/dsh/_logs/phase8
LEDGER="$ROOT/docs/evidence/PHASE8-LEDGER.md"
PARENT='C:/dsh/gmgf'
START="${1:-01}"
mkdir -p "$LOGDIR" "$(dirname "$LEDGER")"
[ -f "$LEDGER" ] || printf '| 包 | codex 退出 | 门禁 | SUMMARY(suite) | SUMMARY(all) | 时间 |\n|---|---|---|---|---|---|\n' > "$LEDGER"

suite_of() { case "$1" in 01) echo svc_core ;; 02) echo svc_state ;; 03) echo svc_io ;; 04) echo svc_host ;; 05) echo integration8 ;; esac; }
min_of()   { case "$1" in 01) echo 60 ;; 02) echo 60 ;; 03) echo 70 ;; 04) echo 70 ;; 05) echo 40 ;; esac; }
allmin_of(){ case "$1" in 01) echo 1961 ;; 02) echo 2021 ;; 03) echo 2091 ;; 04) echo 2161 ;; 05) echo 2201 ;; esac; }

num() { sed -n "s/.*$1=\\([0-9]*\\).*/\\1/p" | tail -1; }

run_suite() {
  local suite="$1" log="$LOGDIR/gate-$suite.log"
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

declare -A checked_logs=()
"$GODOT" --headless --path "$PARENT" --import > "$LOGDIR/import.log" 2>&1
echo "import exit=$?"

for pkg in 01 02 03 04 05; do
  [ "$pkg" \< "$START" ] && continue
  checked_logs=()
  sheet="$ROOT/tasks/P8-$pkg.md"
  clog="$LOGDIR/codex-P8-$pkg.log"
  suite="$(suite_of "$pkg")"
  echo "=================== P8-$pkg ($suite) ==================="

  prompt="你是 GMGF 的执行工程师。禁止 git commit。本次只做任务包 P8-$pkg，不要越界做后面的包。

先完整读 C:/dsh/gmgf/docs/PHASE1-CONTRACT.md、PHASE2-CONTRACT.md、PHASE3-CONTRACT.md、PHASE4-CONTRACT.md、PHASE5-CONTRACT.md、PHASE6-CONTRACT.md、PHASE7-CONTRACT.md、PHASE8-CONTRACT.md（铁律，冲突以 PHASE8 为准），再读任务单原文：

$(cat "$sheet")"

  ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
  crc=$?
  echo "codex exit=$crc  log=$clog"

  if tail -n 30 "$clog" | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止链"
    printf '| P8-%s | %s | QUOTA | - | - | %s |\n' "$pkg" "$crc" "$(date '+%F %T')" >> "$LEDGER"
    exit 90
  fi

  gate_ok=1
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

  case "$pkg" in
    04|05) check compat 10 || gate_ok=0 ;;
  esac

  if [ "$pkg" = "05" ]; then
    check visual 65 || gate_ok=0
    # visual_demo 的 profile 必须仍是 3 个模块（回归保护）
    if grep -q 'id = "vis.score"' "$ROOT/examples/visual_demo/modules/default_profile.tres"; then
      nm=$(grep -c '^id = ' "$ROOT/examples/visual_demo/modules/default_profile.tres")
      echo "    visual_demo profile 模块数=$nm"
      [ "$nm" -eq 3 ] || { echo "  [红] visual_demo profile 被改动（应为 3，实际 $nm）"; gate_ok=0; }
    else
      echo "  [红] visual_demo profile 结构异常"; gate_ok=0
    fi
    imgs="$ROOT/docs/evidence/visual"
    if ls "$imgs"/*.png >/dev/null 2>&1; then
      total=$(ls "$imgs"/*.png | wc -l)
      hashes=$(cd "$imgs" && sha256sum *.png | awk '{print $1}' | sort -u | wc -l)
      minsize=$(cd "$imgs" && stat -c %s *.png | sort -n | head -1)
      echo "    截图：$total 张，去重哈希 $hashes，最小字节 $minsize"
      [ "$hashes" -eq "$total" ] || { echo "  [红] 截图有重复"; gate_ok=0; }
      [ "$minsize" -gt 1000 ] || { echo "  [红] 截图过小"; gate_ok=0; }
    else
      echo "  [红] 缺截图"; gate_ok=0
    fi
  fi

  printf '| P8-%s | %s | exit=%s | %s | %s | %s |\n' "$pkg" "$crc" "$([ $gate_ok -eq 1 ] && echo 0 || echo 1)" "${ssumm:-无}" "${asumm:-无}" "$(date '+%F %T')" >> "$LEDGER"
  grep -hE "^SUMMARY" "${!checked_logs[@]}"

  if [ $gate_ok -ne 1 ] || [ "$crc" -ne 0 ]; then
    echo "P8-$pkg 门禁未过，停止链（后续包依赖它）"; exit 1
  fi
done
echo "PHASE8 全部通过"
