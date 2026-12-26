#!/bin/bash
# 使い方: git-pull-all [ディレクトリ]   (省略時はカレント)
root=${1:-.}
[ -d "$root" ] || { echo "ディレクトリがありません: $root" >&2; exit 2; }
export GIT_TERMINAL_PROMPT=0
ok=0 failed=()

for dir in "$root"/*/; do
  [ -e "$dir/.git" ] || continue
  name=$(basename "$dir")
  printf '== %s\n' "$name"
  if git -C "$dir" pull --ff-only; then
    ok=$((ok + 1))
  else
    failed+=("$name")
  fi
done

printf '\n成功: %d  失敗: %d\n' "$ok" "${#failed[@]}"
if [ "${#failed[@]}" -gt 0 ]; then
  printf '  - %s\n' "${failed[@]}"
  exit 1
fi
