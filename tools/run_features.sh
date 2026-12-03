#!/usr/bin/env bash
# tools/run_features.sh —— 按 docs/feature-list.json 顺序自动推进 Feature。
# 与 run_phaseN.sh 的区别：不再按"阶段/包"组织，而是每个 Feature 一次会话，
# 由索引里的 depends_on 决定顺序；门禁只卡两件事：all 不许缩水且必须增长、compat 必须绿。
#
# 用法：bash tools/run_features.sh [--max N] [--from F0XX]
#   --max N   本次最多推进 N 个 Feature（默认 1；无人值守可给 6）
set -u
ROOT=/c/dsh/gmgf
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
baseline() {
  if [ -f "$BASELINE_FILE" ]; then
    python -c "import json,io;print(json.load(io.open('docs/evidence/feature-baseline.json',encoding='utf-8'))['all'])" 2>/dev/null || echo 0
  else
    echo 0
  fi
}

"$GODOT" --headless --path C:/dsh/gmgf --import > "$LOGDIR/import.log" 2>&1
echo "import exit=$?"

n=0
while [ "$n" -lt "$MAX" ]; do
  if [ -n "$FROM" ]; then FID="$FROM"; FROM=""; else FID=$($PY tools/feature_status.py next); fi
  if [ "$FID" = "NONE" ] || [ -z "$FID" ]; then echo "没有可执行的 Feature"; break; fi

  BASE=$(baseline)
  echo "=================== $FID (baseline all=$BASE) ==================="
  ST=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f['status'] for f in d['features'] if f['id']=='$FID'][0])")
  if [ "$ST" = "in_progress" ] && [ "$(python -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f.get('awaiting_review',False) for f in d['features'] if f['id']=='$FID'][0])")" = "False" ]; then
    echo "  $FID 已在 in_progress（上次跑到一半），跳过 start，直接跑门禁"
    SKIP_CODEX=1
  else
    SKIP_CODEX=0
    $PY tools/feature_status.py start "$FID" || { echo "启动 $FID 失败"; exit 1; }
  fi

  clog="$LOGDIR/codex-$FID.log"
  prompt="你是 GMGF 的执行工程师。禁止 git commit、禁止建分支、禁止 push。本次只做 Feature $FID，做完立刻停，不要顺手做后面的 Feature。

第一步：读 $ROOT/docs/feature-list.json 找到 $FID，再读 $ROOT/docs/features/$FID.json（这是本 Feature 的完整定义与验收标准）。
第二步：读 $ROOT/docs/PHASE8-CONTRACT.md（铁律：引擎耦合禁令、确定性、释放即干净、服务只是机制）与 $ROOT/docs/product.md。
第三步：实现。允许路径按模块划分：core.* -> addons/gmgf/core/<name>/，service.* -> addons/gmgf/core/service/<name>/，gameplay.* -> addons/gmgf/gameplay/<name>/，扩展包 -> addons/gmgf/kits/<name>/；测试放 tests/unit/<name>/ 或 tests/integration/<name>/；并在 tests/run.gd 注册新 suite。
第四步：逐条实现 acceptance_criteria，每条至少一条断言，断言文案里带上实际测到的值（打印出来）。
第五步：亲自跑
  \"$GODOT\" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=all
  \"$GODOT\" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite=compat
必须 all fail=0 且 pass 比 $BASE 至少多 20 条，compat fail=0。
最后输出一段 SUMMARY：本 Feature 新增了哪些文件、每条验收标准对应的断言名、all/compat 的实际数字、以及你认为没做到或做了假设的地方。"

  if [ "${SKIP_CODEX:-0}" -eq 1 ]; then
    crc=0
    echo "codex 跳过（沿用上次已实现的改动）"
  else
    ( cd "$ROOT" && codex exec -m gpt-6.2-sol --dangerously-bypass-approvals-and-sandbox "$prompt" ) > "$clog" 2>&1
    crc=$?
    echo "codex exit=$crc log=$clog"
  fi

  if tail -n 30 "$clog" | grep -qiE "hit your usage limit|insufficient_quota|quota exhausted"; then
    echo "QUOTA 用尽，停止"; $PY tools/feature_status.py reject "$FID" --reason "quota"; exit 90
  fi

  gate() {
    local suite="$1"
    local log="$LOGDIR/gate-$FID-${suite}.log"
    "$GODOT" --headless --path C:/dsh/gmgf -s res://tests/run.gd -- --suite="$suite" > "$log" 2>&1
    local rc=$?
    local s; s=$(grep -h "^SUMMARY " "$log" | tail -1)
    echo "    ${s:-无 SUMMARY}"
    [ $rc -eq 0 ] && [ -n "$s" ] && ! echo "$s" | grep -q "fail=[1-9]"
  }

  ok=1
  gate all || { echo "  [红] all 失败，复跑一次"; gate all || ok=0; }
  AALL=$(grep -h "^SUMMARY " "$LOGDIR/gate-$FID-all.log" | tail -1 | sed -n 's/.*pass=\([0-9]*\).*/\1/p')
  AALL=${AALL:-0}
  [ "$AALL" -ge $((BASE + 20)) ] || { echo "  [红] all 只增 $((AALL - BASE)) 条，不足 20"; ok=0; }
  gate compat || ok=0

  if [ $ok -ne 1 ] || [ $crc -ne 0 ]; then
    $PY tools/feature_status.py reject "$FID" --reason "门禁未过（all=$AALL base=$BASE codex=$crc）"
    echo "$FID 未通过，停止（后面的 Feature 依赖它）"; exit 1
  fi

  $PY tools/feature_status.py await "$FID" --all "$AALL" --compat 10 --note "自动门禁通过，待 Hermes 独立复核"
  # 门禁通过即由调度侧提交（codex 自己禁止 commit），日志留在 _logs/features
  FTITLE=$($PY -c "import json,io;d=json.load(io.open('docs/feature-list.json',encoding='utf-8'));print([f['title'] for f in d['features'] if f['id']=='$FID'][0])")
  git add -A >/dev/null 2>&1
  git -c user.name=hermes -c user.email=hermes@local commit -q -m "feat($FID): $FTITLE（all $AALL/0，compat 10/0）" 2>/dev/null
  echo "$FID 已提交：$(git log --oneline -1)"
  echo "$FID 待复核（不改 done，等独立复核）"
  n=$((n + 1))
done
echo "RUN FEATURES 结束：推进 $n 个，全部等待独立复核"
