#!/usr/bin/env bash
# 在窗口中按固定序列运行 Demo，由 Godot 在绘制结束后调用 save_png。
set -u

project="C:/dsh/gmgf"
G="${G:-C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe}"
capture_dir="docs/evidence/visual"
service_target="service_demo.png"

if cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."; then
  :
else
  status=$?
  printf '无法进入项目目录，exit=%s\n' "$status" >&2
  exit "$status"
fi

if stderr_log=$(mktemp); then
  stdout_log="${stderr_log}.out"
  trap 'rm -f -- "$stderr_log" "$stdout_log"' EXIT
else
  status=$?
  printf '无法创建 stderr 日志，exit=%s\n' "$status" >&2
  exit "$status"
fi

capture_window() {
  local resolution=$1
  shift
  local status=0
  MSYS2_ARG_CONV_EXCL='*' "$G" --path "$project" --display-driver windows \
    --rendering-driver opengl3 --resolution "$resolution" --position 0,0 \
    "$@" \
    >"$stdout_log" 2>"$stderr_log" || status=$?
  cat -- "$stdout_log"
  if (( status != 0 )); then
    printf 'Godot 截图失败，exit=%s，stderr 如下\n' "$status" >&2
    if [[ -s "$stderr_log" ]]; then
      cat -- "$stderr_log" >&2
    else
      printf '（stderr 为空）\n' >&2
    fi
  fi
  return "$status"
}

require_saved() {
  if ! tr -d '\r' < "$stdout_log" | grep -Fxq "$1 saved=$2"; then
    printf '本次进程未写出 %s，脚本 exit=1，Godot exit=0，stderr 如下\n' "$2" >&2
    cat -- "$stderr_log" >&2
    exit 1
  fi
}

visual_scene="res://examples/visual_demo/main.tscn"
capture_window 480x270 "$visual_scene" -- --capture --sequence=idle,move,hit || exit $?
for target in idle.png move.png hit.png; do
  require_saved VISUAL_CAPTURE "$target"
done

capture_window 960x600 "$visual_scene" -- --capture --sequence=idle,move,hit --inspector || exit $?
require_saved VISUAL_CAPTURE inspector.png

capture_window 960x600 res://examples/service_demo/main.tscn \
  -- "--capture=$project/$capture_dir/$service_target" || exit $?
require_saved SERVICE_CAPTURE "$service_target"

declare -A seen=()
shopt -s nullglob
captures=("$capture_dir"/*.png)
min_bytes=0
service_bytes=0
for path in "${captures[@]}"; do
  target=${path##*/}
  if [[ ! -s "$path" ]] || ! bytes=$(wc -c < "$path") || ! hash_line=$(sha256sum -- "$path"); then
    printf '无法读取非空截图 %s/%s，脚本 exit=1，Godot exit=0，stderr 如下\n' "$project" "$path" >&2
    cat -- "$stderr_log" >&2
    exit 1
  fi
  hash=${hash_line%% *}
  if [[ ${seen[$hash]+found} ]]; then
    printf '截图哈希重复：%s 与 %s\n' "${seen[$hash]}" "$target" >&2
    exit 1
  fi
  seen[$hash]=$target
  if (( min_bytes == 0 || bytes < min_bytes )); then
    min_bytes=$bytes
  fi
  if [[ $target == "$service_target" ]]; then
    service_bytes=$bytes
  fi
  printf '%s/%s  %s bytes  sha256=%s\n' "$project" "$path" "$bytes" "$hash"
done

printf 'CAPTURE_SUMMARY pngs=%d unique_sha256=%d min_bytes=%d service_demo_bytes=%d\n' \
  "${#captures[@]}" "${#seen[@]}" "$min_bytes" "$service_bytes"
if (( ${#captures[@]} < 5 || service_bytes <= 10000 )); then
  exit 1
fi
