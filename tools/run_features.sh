#!/usr/bin/env bash
# tools/run_features.sh —— 按 docs/feature-list.json 顺序自动推进 Feature（G-001B 调度侧）。
#
# 流程（对应授权书 §二）：
#   start → 实现者交付 → 范围检查 → 候选冻结（提交）→ await → [独立门禁与审查、accept 由 Hermes 做]
#
# 调度侧负责 start / 范围检查 / 提交候选 / await；codex 不 commit、不 push、不 accept。
# 门禁数字只来自 tools/governance/policy.json，不再在脚本里写死。
#
# 用法：bash tools/run_features.sh [--max N] [--from F0XX]
set -u
# bash 用 MSYS 路径，但 python/git 是原生程序：--repo 必须给原生盘符路径，
# 否则 os.path.abspath("/c/dsh/gmgf") 会变成 C:\c\dsh\gmgf，授权文件永远找不到。
ROOT=/c/dsh/gmgf
ROOT_NATIVE="C:/dsh/gmgf"
GODOT="C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe"
LOGDIR=/c/dsh/_logs/features
mkdir -p "$LOGDIR"
cd "$ROOT" || exit 1

MAX=1
FROM=""
while [ $# -gt 0 ]; do
  case "$1" in
    --max) MAX="$2"; shift 2 ;;
    --from) FROM="$2"; shift 2 ;;
    *) echo "未知参数 $1"; exit 2 ;;
  esac
done

PY=python
BASELINE_FILE="$ROOT/docs/evidence/feature-baseline.json"

read_policy() {
  $PY -c "import json,io;d=json.load(io.open('tools/governance/policy.json',encoding='utf-8'));print(d$1)" 2>/dev/null
}

MIN_DELTA=$(read_policy "['feature_gate']['min_delta_all']")
MIN_DELTA=${MIN_DELTA:-20}

baseline() {
  if [ -f "$BASELINE_FILE" ]; then
    $PY -c "import json,io;print(json.load(io.open('docs/evidence/feature-baseline.json',encoding='utf-8'))['all'])" 2>/dev/null || echo 0
  else
    echo 0
  fi
}

"$GODOT" --headless --path C:/dsh/gmgf --import > "$LOGDIR/import.log" 2>&1
echo "import exit=$?"

n=0
while [ "$n" -lt "$MAX" ]; do
  if [ -n "$FROM" ]; then FID="$FROM"; FROM=""; else
    FID=$($PY tools/feature_status.py next); rc=$?
    if [ $rc -eq 9 ]; then
      echo "PAUSED：存在未完成验收事务，整个队列暂停。先 recover --resume 或 --rollback"
      exit 9
    fi
  fi
  if [ "$FID" = "NONE" ] || [ -z "$FID" ]; then echo "没有可执行的 Feature"; break; fi

  BASE=$(baseline)
  PROFILE=$($PY -c "import json,io;print((json.load(io.open('docs/features/$FID.json',encoding='utf-8')) or {}).get('acceptance_profile','game_framework'))" 2>/dev/null)
  PROFILE=${PROFILE:-game_framework}
  echo "=================== $FID (profile=$PROFILE, baseline all=$BASE, 需 +$MIN_DELTA) ==================="
  ST=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f['status'] for f in d['features'] if f['id']=='$FID'][0])")
  AWAIT=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f.get('awaiting_review',False) for f in d['features'] if f['id']=='$FID'][0])")
  if [ "$ST" = "in_progress" ] && [ "$AWAIT" = "False" ]; then
    echo "  $FID 已在 in_progress（上次跑到一半），跳过 start"
    SKIP_CODEX=1
  elif [ "$ST" = "in_progress" ] && [ "$AWAIT" = "True" ]; then
    echo "  $FID 已交付等待复核，交给 Hermes 独立验收"
    break
  else
    SKIP_CODEX=0
    $PY tools/feature_status.py start "$FID" --by scheduler || { echo "启动 $FID 失败"; exit 1; }
  fi

  if [ "$PROFILE" = "gov_tooling" ] || [ "$PROFILE" = "mixed" ]; then
    CHECKLINE="必须 gov fail=0 skip=0 且通过用例数比 start 时冻结的 gov 基线多 $MIN_DELTA 条，all/compat 不得回归（bash tools/gate.sh all compat gov 全绿）。"
  else
    CHECKLINE="必须 all fail=0 且 pass 比 $BASE 至少多 $MIN_DELTA 条，compat fail=0。"
  fi

  clog="$LOGDIR/codex-$FID.log"
  prompt="你是 GMGF 的执行工程师。禁止 git commit、禁止建分支、禁止 push、禁止自己 await/accept。本次只做 Feature $FID，做完立刻停，不要顺手做后面的 Feature。

第一步：读 $ROOT/docs/feature-list.json 找到 $FID，再读 $ROOT/docs/features/$FID.json（这是本 Feature 的完整定义、验收标准与允许路径）。
第二步：读 $ROOT/AGENTS.md、$ROOT/docs/02-standards/ENGINEERING_STANDARD.md 与 $ROOT/docs/product.md。
第三步：实现。只在 $FID.json 的 allowed_paths 内改动；测试放 tests/unit/<name>/ 或 tests/integration/<name>/；新增 suite 需在 tests/run.gd 的 SUITES 与 _run_suite 分支里登记（协议段只许新增，不许删改既有注册）。
第四步：逐条实现 acceptance_criteria，每条至少一条断言，断言文案里带上实际测到的值。
第五步：亲自跑
  bash $ROOT/tools/gate.sh all compat gov
$CHECKLINE
最后输出一段 SUMMARY：新增了哪些文件、每条验收标准对应的断言名、all/compat 实际数字、以及没做到或做了假设的地方。"

  if [ "${SKIP_CODEX:-0}" -eq 1 ]; then
    crc=0
    echo "codex 跳过（沿用上次已实现的改动）"
  else
    ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
    crc=$?
    echo "codex exit=$crc log=$clog"
  fi

  if tail -n 30 "$clog" 2>/dev/null | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止"; $PY tools/feature_status.py reject "$FID" --reason "quota"; exit 90
  fi

  # 1) 范围检查：改到 allowed_paths 之外立即打回
  if ! $PY tools/governance/check_guard.py scope --feature "$FID" --repo "$ROOT_NATIVE"; then
    $PY tools/feature_status.py reject "$FID" --reason "改动超出 allowed_paths"
    echo "$FID 越界，停止"
    exit 1
  fi

  # 2) 冒烟门禁（只是预检，不作为验收证据）
  gate() {
    local suite="$1"
    local log="$LOGDIR/gate-$FID-${suite}.log"
    if [ "$suite" = "gov" ]; then
      ( cd "$ROOT" && bash tools/gate.sh gov ) > "$log" 2>&1
    else
      "$GODOT" --headless --path "$ROOT_NATIVE" -s res://tests/run.gd -- --suite="$suite" > "$log" 2>&1
    fi
    local rc=$?
    local s; s=$(grep -h 'SUMMARY suite=' "$log" | tail -1)
    echo "    ${s:-无 SUMMARY}"
    [ $rc -eq 0 ] && [ -n "$s" ] && ! echo "$s" | grep -q "fail=[1-9]"
  }
  ok=1
  if [ "$PROFILE" = "gov_tooling" ] || [ "$PROFILE" = "mixed" ]; then
    gate gov || ok=0
    AGOV=$(grep -h 'SUMMARY suite=gov' "$LOGDIR/gate-$FID-gov.log" | tail -1 | sed -n 's/.*pass=\([0-9]*\).*/\1/p')
    AGOV=${AGOV:-0}
    GBASE=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print(([f for f in d['features'] if f['id']=='$FID'][0].get('frozen_baseline') or {}).get('gov',0))")
    GBASE=${GBASE:-0}
    [ "$AGOV" -ge $((GBASE + MIN_DELTA)) ] || { echo "  [红] gov 只增 $((AGOV - GBASE)) 条，不足 $MIN_DELTA"; ok=0; }
  fi
  gate all || { echo "  [红] all 失败，复跑一次"; gate all || ok=0; }
  AALL=$(grep -h 'SUMMARY suite=all' "$LOGDIR/gate-$FID-all.log" | tail -1 | sed -n 's/.*pass=\([0-9]*\).*/\1/p')
  AALL=${AALL:-0}
  case "$PROFILE" in game_framework|mixed) NEEDALL=$((BASE + MIN_DELTA));; *) NEEDALL=$BASE;; esac
  [ "$AALL" -ge "$NEEDALL" ] || { echo "  [红] all=$AALL 低于要求 $NEEDALL（profile=$PROFILE）"; ok=0; }
  gate compat || ok=0

  if [ $ok -ne 1 ] || [ $crc -ne 0 ]; then
    $PY tools/feature_status.py reject "$FID" --reason "预检未过（profile=$PROFILE all=$AALL base=$BASE codex=$crc）"
    echo "$FID 未通过，停止（后面的 Feature 依赖它）"; exit 1
  fi

  # 3) 候选冻结：调度侧提交候选（codex 自己禁止 commit）
  FTITLE=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f['title'] for f in d['features'] if f['id']=='$FID'][0])")
  git add -A >/dev/null 2>&1
  git -c user.name=hermes -c user.email=hermes@local commit -q -m "candidate($FID): $FTITLE（预检 all $AALL/0）" 2>/dev/null
  CAND=$(git rev-parse --short HEAD)
  RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)-$(echo "$FID" | tr '[:upper:]' '[:lower:]')-$CAND"

  # 4) await（操作权在调度侧），之后由 Hermes 独立跑门禁+审查+accept
  $PY tools/feature_status.py await "$FID" --by scheduler --run-id "$RUN_ID" || exit 1
  git add -A >/dev/null 2>&1
  git -c user.name=hermes -c user.email=hermes@local commit -q -m "chore($FID): 候选冻结并 await（run_id=$RUN_ID）" 2>/dev/null
  echo "$FID 候选已冻结：$(git log --oneline -1)"
  echo "$FID 等待独立门禁与验收（run_id=$RUN_ID）"
  n=$((n + 1))
done
echo "RUN FEATURES 结束：推进 $n 个，全部等待独立复核"
