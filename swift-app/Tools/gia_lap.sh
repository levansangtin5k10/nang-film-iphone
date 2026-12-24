#!/bin/bash
# Chạy app trên iPhone giả lập: tự chạm như người dùng rồi chụp từng màn hình. DUOI: đuôi tên kết quả khi chạy ở máy Intel.
set -e
xcodebuild -project NangFilm.xcodeproj -scheme NangFilm -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ds ARCHS=$(uname -m) CODE_SIGNING_ALLOWED=NO build > /tmp/sim.log 2>&1 || { grep error: /tmp/sim.log | sort -u | head; exit 1; }
xcrun simctl list devices available | grep iPhone | head -8
D=$(xcrun simctl list devices available | grep 'iPhone 17 Pro (' | tail -1 | grep -oE '[0-9A-F-]{36}'); xcrun simctl boot $D; xcrun simctl bootstatus $D -b > /dev/null
xcrun simctl install $D /tmp/ds/Build/Products/Debug-iphonesimulator/NangFilm.app; mkdir -p /tmp/man
# dùng app bằng thao tác chạm thật: mở ảnh, Tự động, chọn màu, xóa phông, lưu
mkdir -p /tmp/tay; touch /tmp/moc; xcrun simctl addmedia $D /tmp/anh/caphe0.jpg /tmp/anh/danglong1.jpg || true; xcrun simctl privacy $D grant photos-add com.nangfilm.swift || true; touch /tmp/moc
# bài nặng nhất để cuối: máy vừa khởi động còn bận dựng hệ thống, dễ quá giờ
for t in test1ThuVien test7DiHet test2CaPhe test4BeGai test5QuyOng test6Da; do
  NOW=$(date +%s); TEST_RUNNER_NF_OUT=/tmp/tay xcodebuild test -project Tools/DungThu/DungThu.xcodeproj -scheme Tay -destination "id=$D" -derivedDataPath /tmp/dt -only-testing:Tay/Tay/$t > /tmp/tay/$t.log 2>&1 || echo "$t chua dat"
  grep -E '^TAY|error:|TEST (SUCC|FAIL)' /tmp/tay/$t.log | sort -u | head -12; echo "$t $(( $(date +%s) - NOW )) giay"
  find ~/Library/Developer/CoreSimulator/Devices/$D/data/Media/DCIM -type f -newer /tmp/moc \( -iname '*.heic' -o -iname '*.jpg' \) | while read x; do sips -s format jpeg -s formatOptions 92 "$x" --out /tmp/tay/${t}_$(basename "$x" | cut -d. -f1)_daluu.jpg > /dev/null; done; touch /tmp/moc
done
bash Tools/gui.sh tay$DUOI /tmp/tay || true
[ -z "$DUOI" ] || exit 0
shot() { n=$1; shift; xcrun simctl terminate $D com.nangfilm.swift 2>/dev/null || true; env "$@" xcrun simctl launch --console-pty $D com.nangfilm.swift -AppleLanguages "(${NN:-vi})" -AppleLocale ${NN:-vi} > /tmp/man/$n.log 2>&1 & sleep 16; xcrun simctl io $D screenshot /tmp/man/$n.png; }
# bản tiếng Anh: soi chữ dài có bị cắt không
NN=en; for i in 0 1 2 3 4 5 6 8 9; do shot en$i SIMCTL_CHILD_NF_TAB=$i; done; shot en10 SIMCTL_CHILD_NF_SHOOT=1; shot en11 SIMCTL_CHILD_NF_ABOUT=1; NN=vi; shot 9caidat SIMCTL_CHILD_NF_ABOUT=1
shot 0cam A=1; shot 1film SIMCTL_CHILD_NF_TAB=1; shot 0tudong SIMCTL_CHILD_NF_BEAUTY=1; shot 2sang SIMCTL_CHILD_NF_TAB=2 SIMCTL_CHILD_NF_MENU=1; shot 4phong SIMCTL_CHILD_NF_TAB=4; shot 5mau SIMCTL_CHILD_NF_TAB=5; shot 7diem SIMCTL_CHILD_NF_TAB=7; shot 7cat SIMCTL_CHILD_NF_TAB=8; shot 8khung SIMCTL_CHILD_NF_TAB=9 SIMCTL_CHILD_NF_CAM=ky SIMCTL_CHILD_NF_SAVE=1; shot 8ngay SIMCTL_CHILD_NF_TAB=9 SIMCTL_CHILD_NF_DAY=1; shot 9chup SIMCTL_CHILD_NF_SHOOT=1
cat /tmp/man/*.log | grep -v '^$' | tail -30; ls ~/Library/Logs/DiagnosticReports 2>/dev/null | head
cp ~/Library/Logs/DiagnosticReports/NangFilm* /tmp/man/ 2>/dev/null || true
