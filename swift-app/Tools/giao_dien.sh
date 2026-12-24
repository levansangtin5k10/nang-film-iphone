#!/bin/bash
# Chạy thử riêng phần giao diện (nhánh giao-dien): bài chạm, ảnh từng màn hình trên máy to và máy nhỏ, đo nhịp kéo.
# BAI: các bài chạm cần chạy, cách nhau bằng dấu cách.
xcodebuild -project NangFilm.xcodeproj -scheme NangFilm -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ds ARCHS=$(uname -m) CODE_SIGNING_ALLOWED=NO build > /tmp/sim.log 2>&1 || { grep error: /tmp/sim.log | sort -u | head -40; exit 1; }
grep 'warning:' /tmp/sim.log | grep NangFilm/UI | sort -u | head -20
APP=/tmp/ds/Build/Products/Debug-iphonesimulator/NangFilm.app; mkdir -p /tmp/man /tmp/tay
RT=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]+' | sort -V | tail -1); echo "$RT"
may() { xcrun simctl create "$1" "com.apple.CoreSimulator.SimDeviceType.$2" "$RT"; }
mo() { xcrun simctl boot $1; xcrun simctl bootstatus $1 -b > /dev/null; xcrun simctl install $1 $APP; xcrun simctl privacy $1 grant photos-add com.nangfilm.swift || true; }
shot() { n=$1; shift; xcrun simctl terminate $D com.nangfilm.swift 2>/dev/null; env "$@" xcrun simctl launch --console-pty $D com.nangfilm.swift -AppleLanguages "($NN)" -AppleLocale $NN > /tmp/man/$n.log 2>&1 & sleep ${CHO:-15}; xcrun simctl io $D screenshot /tmp/man/$n.png > /dev/null 2>&1; }
E=SIMCTL_CHILD_NF
D=$(may to iPhone-17-Pro); mo $D; xcrun simctl addmedia $D /tmp/anh/caphe0.jpg /tmp/anh/danglong1.jpg || true
for t in $BAI; do
  NOW=$(date +%s); TEST_RUNNER_NF_OUT=/tmp/tay xcodebuild test -project Tools/DungThu/DungThu.xcodeproj -scheme Tay -destination "id=$D" -derivedDataPath /tmp/dt -only-testing:Tay/Tay/$t > /tmp/tay/$t.log 2>&1 || echo "$t chua dat"
  grep -E '^TAY|error:|TEST (SUCC|FAIL)' /tmp/tay/$t.log | sort -u | head -14; echo "$t $(( $(date +%s) - NOW )) giay"
done
NN=vi; CHO=40 shot nhip ${E}_BENCH=1 ${E}_PHOTO=/tmp/anh/danglong1.jpg; grep NF_BENCH /tmp/man/nhip.log
shot nghieng ${E}_TAB=8 ${E}_TILT=1; shot caidat ${E}_ABOUT=1; shot chupphoi ${E}_SHOOT=1 ${E}_LONG=8; shot chupthuong ${E}_SHOOT=1 ${E}_LONG=0
NN=en; for i in 0 1 2 3 4 5 7 8 9; do shot en$i ${E}_TAB=$i; done; shot enchup ${E}_SHOOT=1; shot encaidat ${E}_ABOUT=1
xcrun simctl shutdown $D
# máy nhỏ nhất còn được iOS mới hỗ trợ
if D=$(may nho iPhone-SE-3rd-generation); then
  mo $D; for NN in vi en; do for i in 0 1 2 4 5 7 8 9; do shot nho_$NN$i ${E}_TAB=$i; done; shot nho_${NN}chup ${E}_SHOOT=1; done; xcrun simctl shutdown $D
fi
if D=$(may bang iPad-Air-11-inch-M3); then mo $D; NN=vi; for i in 1 4; do CHO=25 shot ipad$i ${E}_TAB=$i; done; fi
cp ~/Library/Logs/DiagnosticReports/NangFilm* /tmp/man/ 2>/dev/null; ls /tmp/man | grep -i ips; true
