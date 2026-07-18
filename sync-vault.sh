#!/usr/bin/env bash
# K-me Obsidian Vault(~/Documents/kme) → content/ 동기화 후 index.md 생성
# 배포 사본의 frontmatter title을 파일명으로 통일(탐색기 번호순 정렬용)
set -e
VAULT="$HOME/Documents/kme"
DEST="$(cd "$(dirname "$0")" && pwd)/content"
rsync -av --delete \
  --include="*.md" --include="*.png" --include="*.jpg" --include="*.jpeg" \
  --exclude=".obsidian/" --exclude="*" \
  "$VAULT/" "$DEST/" >/dev/null
python3 - "$VAULT" "$DEST" <<'PY'
import sys, re, os, glob
vault, dest = sys.argv[1], sys.argv[2]

def set_title(text, title):
    fm = re.match(r"^---\n(.*?)\n---\n", text, flags=re.S)
    if fm:
        body_fm = fm.group(1)
        if re.search(r"^title:", body_fm, flags=re.M):
            body_fm = re.sub(r"^title:.*$", f"title: {title}", body_fm, count=1, flags=re.M)
        else:
            body_fm = f"title: {title}\n" + body_fm
        return f"---\n{body_fm}\n---\n" + text[fm.end():]
    return f"---\ntitle: {title}\n---\n\n" + text

# 1) 모든 md: title = 파일명(확장자 제외) → 탐색기 정렬이 00,01,02... 순
for path in glob.glob(os.path.join(dest, "*.md")):
    name = os.path.splitext(os.path.basename(path))[0]
    if name == "index":
        continue
    text = open(path, encoding="utf-8").read()
    open(path, "w", encoding="utf-8").write(set_title(text, name))

# 2) 홈페이지: 00 시작하기 본문 → index.md
src = os.path.join(vault, "00 시작하기.md")
body = open(src, encoding="utf-8").read()
body = re.sub(r"^---\n.*?\n---\n", "", body, count=1, flags=re.S)
open(os.path.join(dest, "index.md"), "w", encoding="utf-8").write(
    "---\ntitle: K-me 인수인계 · 시작하기\n---\n\n" + body)
print("index.md + titles OK")
PY
echo "sync done: $(ls "$DEST" | wc -l) files"
