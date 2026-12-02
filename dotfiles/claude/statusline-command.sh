#!/bin/bash
# Claude Code status line: robbyrussell look plus Claude info.
input=$(cat)

cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // empty')
[ -z "$cwd" ] && cwd=$(pwd)
model=$(echo "$input" | jq -r '.model.display_name // empty')
used=$(echo "$input" | jq -r '.context_window.used_percentage // empty')

dir=$(basename "$cwd")

out=$(printf '\033[1;32m➜\033[0m  \033[36m%s\033[0m' "$dir")

branch=$(git --no-optional-locks -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null \
  || git --no-optional-locks -C "$cwd" rev-parse --short HEAD 2>/dev/null)
if [ -n "$branch" ]; then
  out="$out$(printf ' \033[1;34mgit:(\033[31m%s\033[34m)\033[0m' "$branch")"
fi

sep=$(printf ' \033[2m│\033[0m ')
[ -n "$model" ] && out="$out$sep$model"
if [ -n "$used" ]; then
  out="$out$sep$(printf 'ctx %.0f%%' "$used")"
fi

printf '%s' "$out"
