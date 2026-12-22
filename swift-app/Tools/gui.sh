#!/bin/bash
# Gửi kết quả build vào một bản phát hành NHÁP: chỉ người có quyền ghi vào kho mới thấy và tải được.
#   gui.sh <tên> <thư mục hoặc file>
set -e
[ -e "$2" ] || exit 0
F=/tmp/$1-$GITHUB_RUN_NUMBER.zip; rm -f "$F"; (cd "$(dirname "$2")" && zip -qr "$F" "$(basename "$2")")
R=repos/$GITHUB_REPOSITORY
ID=$(gh api "$R/releases?per_page=50" -q '.[]|select(.draft and .name=="ban-thu-swift-'$1'")|.id' | head -1)
[ -n "$ID" ] || ID=$(gh api -X POST "$R/releases" -f tag_name=ban-thu-swift-$1 -f name=ban-thu-swift-$1 -F draft=true -f body='Bản thử, tự tạo khi build.' -q .id)
gh api "$R/releases/$ID/assets?per_page=100" -q '.[].id' | while read a; do gh api -X DELETE "$R/releases/assets/$a"; done
curl -sSf -X POST -H "Authorization: Bearer $GH_TOKEN" -H 'Content-Type: application/zip' --data-binary @"$F" "https://uploads.github.com/$R/releases/$ID/assets?name=$(basename "$F")" -o /dev/null && echo "da gui $F"
