#!/usr/bin/env bash
# 在窗口中按固定序列运行 Demo，由 Godot 在绘制结束后调用 save_png。
set -u

project="C:/dsh/gmgf"
G="${G:-C:/Godot_v4.5-stable_win64.exe/Godot_v4.5-stable_win64_console.exe}"
targets=(idle.png move.png hit.png)

if cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."; then
  :
else
  status=$?
  printf '无法进入项目目录，exit=%s\n' "$status" >&2
  exit "$status"
fi

if stderr_log=$(mktemp); then
  trap 'rm -f -- "$stderr_log"' EXIT
else
  status=$?
  printf '无法创建 stderr 日志，exit=%s\n' "$status" >&2
  exit "$status"
fi

if MSYS2_ARG_CONV_EXCL='*' "$G" --path "$project" --display-driver windows \
  --rendering-driver opengl3 --resolution 480x270 --position 0,0 \
  res://examples/visual_demo/main.tscn -- --capture --sequence=idle,move,hit 2>"$stderr_log"; then
  status=0
else
  status=$?
fi

if (( status != 0 )); then
  printf 'Godot 截图失败，exit=%s，stderr 如下\n' "$status" >&2
  if [[ -s "$stderr_log" ]]; then
    cat -- "$stderr_log" >&2
  else
    printf '（stderr 为空）\n' >&2
  fi
  exit "$status"
fi

for target in "${targets[@]}"; do
  path="docs/evidence/visual/$target"
  if [[ ! -s "$path" ]] || ! bytes=$(wc -c < "$path"); then
    printf '无法读取非空截图 %s/%s，脚本 exit=1，Godot exit=0，stderr 如下\n' "$project" "$path" >&2
    cat -- "$stderr_log" >&2
    exit 1
  fi
  printf '%s/%s  %s bytes\n' "$project" "$path" "$bytes"
done
