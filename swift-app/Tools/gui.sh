#!/bin/bash
# Gửi kết quả build vào một bản phát hành NHÁP: chỉ người có quyền ghi vào kho mới thấy và tải được.
#   gui.sh <tên> <thư mục hoặc file>
set -e
[ -e "$2" ] || exit 0
# nhánh khác swift-native gửi vào bản nháp riêng, không đè kết quả của nhau
N=$1; [ "${GITHUB_REF_NAME:-swift-native}" = swift-native ] || N="$1-$GITHUB_REF_NAME"
set -- "$N" "$2"
F=/tmp/$1-$GITHUB_RUN_NUMBER.zip; rm -f "$F"; (cd "$(dirname "$2")" && zip -qr "$F" "$(basename "$2")")
R=repos/$GITHUB_REPOSITORY
# mạng của máy dựng đôi lúc đứt: thử lại vài lần
for k in 1 2 3 4 5 6; do gh api "$R" -q .id > /dev/null 2>&1 && break; sleep $((k * 10)); done
ID=$(gh api "$R/releases?per_page=50" -q '.[]|select(.draft and .name=="ban-thu-swift-'$1'")|.id' | head -1)
[ -n "$ID" ] || ID=$(gh api -X POST "$R/releases" -f tag_name=ban-thu-swift-$1 -f name=ban-thu-swift-$1 -F draft=true -f body='Bản thử, tự tạo khi build.' -q .id)
# bản dựng lại của lần cũ không được đè lên kết quả mới hơn
MOI=$(gh api "$R/releases/$ID/assets?per_page=100" -q '.[].name' | grep -oE '[0-9]+\.zip$' | cut -d. -f1 | sort -n | tail -1 || true)
[ "${MOI:-0}" -le "$GITHUB_RUN_NUMBER" ] || { echo "da co ban $MOI moi hon"; exit 0; }
# hai máy cùng dựng một lần: máy tới sau thôi, và chỉ xóa bản cũ khi bản mới đã lên đủ
T=$(basename "$F"); ds() { gh api "$R/releases/$ID/assets?per_page=100" -q '.[]|[.id,.name,.state]|@tsv'; }
if ds | grep -q "$T	uploaded"; then echo "may kia da gui $T"; exit 0; fi
curl -sSf --retry 5 --retry-all-errors -X POST -H "Authorization: Bearer $GH_TOKEN" -H 'Content-Type: application/zip' --data-binary @"$F" "https://uploads.github.com/$R/releases/$ID/assets?name=$T" -o /dev/null || echo "gui $T bi loi"
if ds | grep -q "$T	uploaded"; then ds | grep -v "	$T	" | cut -f1 | while read a; do gh api -X DELETE "$R/releases/assets/$a"; done; echo "da gui $F"; fi
