#!/usr/bin/env bash
# 使用锁定引擎执行离线门禁，逐项保留原始输出。
set -u

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -W)" || exit 1
G='C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe'
LOGDIR="$(mktemp -d)" || exit 1
gate_exit=0

run_step() {
  local name="$1" step_exit=0
  shift
  timeout 120s "$@" > "$LOGDIR/$name.log" 2>&1 || step_exit=$?
  printf '\n[%s] exit=%d\n' "$name" "$step_exit"
  cat "$LOGDIR/$name.log"
  if (( step_exit != 0 )); then
    gate_exit=1
  fi
  return "$step_exit"
}

check_summary() {
  local step="$1" suite="$2" summary
  summary="$(tr -d '\r' < "$LOGDIR/$step.log" | grep '^SUMMARY ')"
  if [[ ! "$summary" =~ ^SUMMARY\ suite=$suite\ pass=[1-9][0-9]*\ fail=0\ skip=0$ ]]; then
    printf '[%s] SUMMARY 未通过门禁\n' "$step"
    gate_exit=1
  fi
}

run_step import "$G" --headless --path "$ROOT" --import
if grep -aiEq 'SCRIPT ERROR|Parse Error' "$LOGDIR/import.log"; then
  printf '[import] 发现脚本或解析错误\n'
  gate_exit=1
fi

run_step all "$G" --headless --path "$ROOT" -s res://tests/run.gd -- --suite=all
check_summary all all

if run_step make_host python "$ROOT/tools/compat_host/make_host.py"; then
  host="$(tr -d '\r' < "$LOGDIR/make_host.log")"
  if [[ -n "$host" && -d "$host" ]]; then
    run_step compat "$G" --headless --path "$host" -s res://tests/compatibility/compat_runner.gd
    check_summary compat compat
  else
    printf '[compat] 生成器未返回有效的宿主目录\n'
    gate_exit=1
  fi
else
  printf '[compat] 宿主生成失败，未执行\n'
fi

printf '\n门禁日志 %s\n' "$(cd -- "$LOGDIR" && pwd -W)"
printf 'Phase 1 gate exit=%d\n' "$gate_exit"
exit "$gate_exit"
