#!/usr/bin/env bash
# K-me Obsidian Vault(~/Documents/kme) → content/ 동기화 후 index.md 생성
set -e
VAULT="$HOME/Documents/kme"
DEST="$(cd "$(dirname "$0")" && pwd)/content"
rsync -av --delete \
  --include="*.md" --include="*.png" --include="*.jpg" --include="*.jpeg" \
  --exclude=".obsidian/" --exclude="*" \
  "$VAULT/" "$DEST/"
# 홈페이지: 00 시작하기 내용을 index.md로 (frontmatter title 교체)
python3 - "$VAULT" "$DEST" <<'PY'
import sys, re, os
vault, dest = sys.argv[1], sys.argv[2]
src = os.path.join(vault, "00 시작하기.md")
body = open(src, encoding="utf-8").read()
# 기존 frontmatter 제거 후 새로 부여
body = re.sub(r"^---\n.*?\n---\n", "", body, count=1, flags=re.S)
fm = "---\ntitle: K-me 인수인계 · 시작하기\n---\n\n"
open(os.path.join(dest, "index.md"), "w", encoding="utf-8").write(fm + body)
print("index.md generated")
PY
echo "sync done: $(ls "$DEST" | wc -l) files"
