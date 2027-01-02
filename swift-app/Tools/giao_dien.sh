#!/bin/bash
# Chạy thử riêng phần giao diện (nhánh giao-dien). PHAN chọn việc, để chia cho nhiều máy chạy cùng lúc:
#   phoi       thử gộp khung hình phơi sáng, đo nhịp kéo
#   toc        đo tốc độ lõi ngay trên máy Mac
#   man        ảnh từng màn hình trên máy to, hai thứ tiếng
#   nho        ảnh từng màn hình trên máy nhỏ nhất và iPad
#   test...    các bài chạm, cách nhau bằng dấu cách
A=$(uname -m); mkdir -p /tmp/man /tmp/tay; xcrun metal --version > /dev/null 2>&1 || xcodebuild -downloadComponent MetalToolchain | tail -1
RT=$(xcrun simctl list runtimes | grep -oE 'com.apple.CoreSimulator.SimRuntime.iOS-[0-9-]+' | sort -V | tail -1); echo "$RT $A"
# Không bật máy giả lập trong lúc dịch: hai việc giành nhau 4 nhân, dịch mất 18 tới 27 phút thay vì 6 phút rưỡi (đo ngày 26-12-2026).
sudo mdutil -a -i off > /dev/null 2>&1      # máy Mac thôi lập chỉ mục tìm kiếm các tệp vừa dịch
xcodebuild -project NangFilm.xcodeproj -scheme NangFilm -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath /tmp/ds ARCHS=$A SWIFT_OPTIMIZATION_LEVEL=-O SWIFT_COMPILATION_MODE=wholemodule COMPILER_INDEX_STORE_ENABLE=NO CODE_SIGNING_ALLOWED=NO build > /tmp/sim.log 2>&1 || { grep error: /tmp/sim.log | sort -u | head -40; exit 1; }
# Engine còn được dịch cho macOS để dựng ảnh thử: có hàm chỉ iPhone mới có nên phải kiểm cả hai. Một máy kiểm là đủ, nhánh giao-dien thì đã có dich-nhanh.yml kiểm.
[[ "$PHAN" == *CaPhe* || "$PHAN" == *PhoDem* || "$GITHUB_REF_NAME" == giao-dien* ]] || swiftc -typecheck -swift-version 5 NangFilm/Engine/*.swift Tools/SoNua.swift > /tmp/man/mac.log 2>&1 || { echo "LOI: Engine không dịch được cho macOS"; grep error: /tmp/man/mac.log | sort -u | head -40; exit 1; }
echo "dịch xong sau $SECONDS giây"
APP=/tmp/ds/Build/Products/Debug-iphonesimulator/NangFilm.app
may() { D=$(xcrun simctl create "$1" "com.apple.CoreSimulator.SimDeviceType.$2" "$RT") || return 1; xcrun simctl boot $D; xcrun simctl bootstatus $D -b > /dev/null; echo "bật máy xong ở giây $SECONDS"; xcrun simctl install $D $APP; xcrun simctl privacy $D grant photos-add com.nangfilm.swift || true; xcrun simctl privacy $D grant camera com.nangfilm.swift || true; }
E=SIMCTL_CHILD_NF; NN=vi
# Chụp khi app báo màn hình đã yên (NF_SAN), hoặc sau đúng CHO giây nếu có đặt.
shot() {
  n=$1; shift; xcrun simctl terminate $D com.nangfilm.swift 2>/dev/null
  env "$@" xcrun simctl launch --console-pty $D com.nangfilm.swift -AppleLanguages "($NN)" -AppleLocale $NN > /tmp/man/$n.log 2>&1 &
  if [ -n "$CHO" ]; then sleep $CHO; else for i in $(seq ${LAU:-100}); do grep -q NF_SAN /tmp/man/$n.log && break; sleep 1; done; [ $i -lt ${LAU:-100} ] || echo "$n: chờ quá $i giây"; sleep 1; fi
  xcrun simctl io $D screenshot /tmp/man/$n.png > /dev/null 2>&1
}
thu() { xcrun -sdk iphonesimulator swiftc -O -swift-version 5 -target $A-apple-ios17.0-simulator NangFilm/Engine/*.swift Tools/PhoiThu/main.swift -o /tmp/phoi 2>&1 | grep error: | sort -u | head -40; }
case "$PHAN" in
phoi)
  may to iPhone-17-Pro
  thu
  for n in pho0 dem0 neon0; do f=$(ls /tmp/anh/$n.* 2>/dev/null | head -1); [ -z "$f" ] || xcrun simctl spawn $D /tmp/phoi "$PWD/NangFilm" "$f" /tmp/man/phoi_$n 2>&1 | grep -E 'PHOI|rror' | tee -a /tmp/man/phoi.log; done
  xcrun simctl spawn $D /tmp/phoi "$PWD/NangFilm" khop 2>&1 | grep -E 'KHOP|rror' | tee /tmp/man/khop.log ;;
lien)
  # chụp liên tiếp: hai tấm tráng phía sau, ô ảnh gần nhất hiện ở góc
  may to iPhone-17-Pro; LAU=400; sleep 60; shot lien ${E}_SHOOT=1 ${E}_BURST=1; shot mat ${E}_LOOSE=1
  # tắt app khi đang tráng dở, mở lại phải làm nốt
  xcrun simctl terminate $D com.nangfilm.swift; env ${E}_SHOOT=1 ${E}_BURST=1 xcrun simctl launch --console-pty $D com.nangfilm.swift > /tmp/man/dut.log 2>&1 &
  for i in $(seq 200); do grep -q "NF_BURST b" /tmp/man/dut.log && break; sleep 1; done; sleep 4; CHO=150 shot lai ${E}_RESUME=1; grep -hE "NF_BURST|NF_LOOSE|NF_RESUME" /tmp/man/*.log ;;
nhip)
  may to iPhone-17-Pro; sleep 60; CHO=5 shot nhip ${E}_BENCH=1 ${E}_PHOTO=/tmp/anh/danglong1.jpg
  for i in $(seq 300); do grep -q "NF_BENCH xong" /tmp/man/nhip.log && break; sleep 1; done; xcrun simctl io $D screenshot /tmp/man/nhip.png > /dev/null 2>&1; grep NF_BENCH /tmp/man/nhip.log || { echo "không có số đo sau $i giây"; pgrep -fl NangFilm.app; sleep 20; HONG=1; } ;;
toc)
  # đo tốc độ lõi trên máy Mac, không bật máy giả lập nên không bị máy quá tải làm sai số
  # bản cũ (GOC) và bản đang có chạy xen kẽ trên cùng một máy
  git fetch -q --depth 1 origin "$(git ls-remote origin swift-native | cut -f1)"; mkdir -p /tmp/goc && git archive FETCH_HEAD NangFilm | tar x -C /tmp/goc
  xcrun coremlcompiler compile NangFilm/Resources/XaGan.mlpackage /tmp > /dev/null
  dich() { swiftc -O -swift-version 5 "$1"/NangFilm/Engine/*.swift Tools/SoNua.swift Tools/DoThu/main.swift -o "$2" 2>&1 | grep error: | sort -u | head -40; }
  dich /tmp/goc /tmp/do_cu; dich "$PWD" /tmp/do_moi; sleep 20
  for l in 1 2; do for b in cu moi; do echo "DO == $b $l"; N="$PWD"; [ $b = cu ] && N=/tmp/goc; /tmp/do_$b "$N/NangFilm" $(ls /tmp/anh/{danglong1,treem0,pho0,caphe0}.* 2>/dev/null) 2>&1 | grep -E '^DO|rror'; done; done | tee /tmp/man/toc.log ;;
phim)
  # video thành ảnh phơi sáng: ghi một video dọc có hai đèn chạy, rồi cho app gộp video đó
  may to iPhone-17-Pro; thu; xcrun simctl spawn $D /tmp/phoi "$PWD/NangFilm" phim /tmp/thu.mov 2>&1 | grep PHIM; sleep 30
  LAU=300 shot phim ${E}_FILM=/tmp/thu.mov; for i in $(seq 200); do grep -q NF_FILM /tmp/man/phim.log && break; sleep 1; done; sleep 3; xcrun simctl io $D screenshot /tmp/man/phim_xong.png > /dev/null 2>&1; grep NF_FILM /tmp/man/phim.log ;;
treo)
  # mở ảnh đêm nhiều lần, đo thời gian; quá 90 giây thì ghi lại app đang kẹt ở hàm nào
  may to iPhone-17-Pro; sleep 60
  for k in 1 2 3 4; do for n in pho0 dem0 neon0; do f=$(ls /tmp/anh/$n.* 2>/dev/null | head -1); [ -n "$f" ] || continue
    T0=$(date +%s); LAU=90 shot treo_${n}_$k ${E}_PHOTO=$f; T=$(($(date +%s) - T0)); echo "TREO $n lan $k $T giay, tai $(sysctl -n vm.loadavg)" | tee -a /tmp/man/treo.log
    [ $T -lt 85 ] || { P=$(pgrep -f 'NangFilm.app/NangFilm' | head -1); [ -z "$P" ] || sample $P 5 -file /tmp/man/ket_${n}_$k.txt > /dev/null 2>&1; }
  done; done ;;
man)
  may to iPhone-17-Pro
  # mở RAW: chụp sớm để thấy bản xem trước, rồi chụp lúc xong
  R=$(ls /tmp/anh/raw0.* 2>/dev/null | head -1); [ -z "$R" ] || { CHO=7 shot raw1 ${E}_PHOTO=$R; sleep 20; xcrun simctl io $D screenshot /tmp/man/raw2.png > /dev/null 2>&1; }
  shot nghieng ${E}_TAB=8 ${E}_TILT=1; shot caidat ${E}_ABOUT=1; shot chupphoi ${E}_SHOOT=1 ${E}_LONG=8; shot chupthuong ${E}_SHOOT=1 ${E}_LONG=0
  NN=en; for i in 0 1 2 3 4 5 7 8 9; do shot en$i ${E}_TAB=$i; done; shot enchup ${E}_SHOOT=1 ${E}_LONG=3; shot encaidat ${E}_ABOUT=1 ;;
mayphim)
  # kiểu chụp Máy phim trên máy to, máy nhỏ nhất, hai thứ tiếng
  LAU=300      # máy giả lập vừa tạo có khi mất hơn hai phút mới mở xong app
  may to iPhone-17-Pro; shot mp_vi ${E}_TIENG=1 ${E}_SHOOT=1 ${E}_PHIM=1 ${E}_LONG=0; shot mp_gon ${E}_SHOOT=1 ${E}_LONG=0; NN=en; shot mp_en ${E}_SHOOT=1 ${E}_PHIM=1 ${E}_LONG=8; NN=vi
  xcrun simctl shutdown $D; may nho iPhone-SE-3rd-generation && shot mp_nho ${E}_SHOOT=1 ${E}_PHIM=1 ${E}_LONG=0 ;;
nhan)
  # nhãn PRO trên ô máy, ô màu, ống kính và trong máy ảnh
  LAU=300; may to iPhone-17-Pro; shot nhan_may ${E}_TAB=0 ${E}_CAM=dem; shot nhan_film ${E}_TAB=1 ${E}_CAM=dem; shot nhan_xoa ${E}_TAB=4; shot nhan_chup ${E}_SHOOT=1 ${E}_LONG=0 ;;
nho)
  # ảnh thật chứ không phải ảnh mẫu: ảnh mẫu ẩn các nút và dấu nổi trên ảnh. Ảnh ngang thì khung ảnh thấp, nút dễ che nhất.
  LAU=300; may nho iPhone-SE-3rd-generation || exit 1
  for f in /tmp/anh/{dem,pho,caphe,neon,treem}*.jpg; do set -- $(sips -g pixelWidth -g pixelHeight "$f" 2>/dev/null | awk '/pixel/ {print $2}'); [ "${1:-0}" -gt $((${2:-1} * 5 / 4)) ] && { NGANG=$(basename "$f" .jpg); break; }; done; echo "ảnh ngang: $NGANG"
  for NN in vi en; do
    for i in 0 1 2 4 5 7 8 9; do shot nho_$NN$i ${E}_TAB=$i ${E}_PHOTO=/tmp/anh/danglong1.jpg ${E}_DAQUEN=1; done
    for i in 1 4; do shot ngang_$NN$i ${E}_TAB=$i ${E}_PHOTO=/tmp/anh/$NGANG.jpg ${E}_DAQUEN=1; done
    shot nho_${NN}chup ${E}_SHOOT=1 ${E}_LONG=8
  done ;;
nhay)
  may to iPhone-17-Pro; sleep 45; LAU=500; f=$(ls /tmp/anh/danglong1.* /tmp/anh/*.jpg 2>/dev/null | head -1); shot nhay ${E}_NHAY=1 ${E}_DAQUEN=1 ${E}_PHOTO=$f; shot cham ${E}_NHAY=1 ${E}_CHAM=1 ${E}_DAQUEN=1 ${E}_PHOTO=$f; grep -h NF_NHAY /tmp/man/nhay.log /tmp/man/cham.log ;;
caidat)
  LAU=300; may nho iPhone-SE-3rd-generation; for NN in vi en; do shot caidat_$NN ${E}_ABOUT=1; shot chao_$NN ${E}_DAQUEN=1; done ;;
cat)
  # cắt tự do: khung đang kéo, sau khi cắt, cắt trên ảnh nghiêng, cắt khi khóa tỉ lệ
  may to iPhone-17-Pro; for i in 1 2 3 4; do shot cat$i ${E}_TAB=8 ${E}_CROP=$i; done ;;
*)
  M=iPhone-17-Pro; [[ "$PHAN" == *MaySE* ]] && M=iPhone-SE-3rd-generation      # bài máy nhỏ chạy trên iPhone SE
  may to $M; xcrun simctl addmedia $D /tmp/anh/caphe0.jpg /tmp/anh/danglong1.jpg || true
  [[ "$PHAN" == *KhongQuyen* ]] && { xcrun simctl privacy $D revoke photos-add com.nangfilm.swift; xcrun simctl privacy $D revoke photos com.nangfilm.swift; } || true      # bài không cho lưu vào Ảnh
  # máy giả lập vừa tạo còn bận sắp xếp dữ liệu, thử ngay thì chậm gấp mấy lần hoặc không mở nổi bài thử
  # tắt các việc nền hay gọi mạng của hệ thống trong máy giả lập: app không dùng tới mà chúng chiếm gần hết máy sau khi bật
  for d in apsd triald amsengagementd mobileassetd coreidvd; do xcrun simctl spawn $D launchctl bootout system/com.apple.$d > /dev/null 2>&1 && echo "đã tắt $d" || echo "không tắt được $d"; done
  for i in $(seq 10); do pkill -f BackgroundShortcutRunner; sleep 10; L=$(top -l 2 -n 0 | awk '/CPU usage/ { n = int($7) } END { print n }'); [ $i -gt 1 ] && [ "${L:-0}" -ge 30 ] && break; done; echo "chờ $i lượt tới giây $SECONDS, máy rảnh $L%"; ps -Aro %cpu,comm | head -14 | sed 's|/.*/||'      # việc nào đang chiếm máy
  # ghi lại app đang làm gì mỗi 100 giây, để khi bài thử chờ quá lâu còn biết là chậm hay kẹt
  ( n=0; while sleep 100; do P=$(pgrep -f 'NangFilm.app/NangFilm' | head -1); [ -z "$P" ] || { n=$((n + 1)); sample $P 2 -file /tmp/tay/app_$n.txt > /dev/null 2>&1; }; done ) & CANH=$!
  # bài video thành ảnh phơi sáng: dựng sẵn video thử có hai đèn chạy
  [[ "$PHAN" == *PhoiSang* ]] && { thu; xcrun simctl spawn $D /tmp/phoi "$PWD/NangFilm" phim /tmp/thu.mov 2>&1 | grep PHIM; ls -l /tmp/thu.mov; }
  for t in $PHAN; do
    NOW=$(date +%s); for lan in 1 2; do
      # có lần máy giả lập đứng hẳn, 18 phút không mở nổi bài thử: 7 phút chưa bắt đầu thì ngắt, khởi động lại máy giả lập rồi thử lại
      rm -f /tmp/dung; ( sleep 420; grep -q 'Test Case.*started' /tmp/tay/$t.log || { touch /tmp/dung; pkill -x xcodebuild; } ) & GAC=$!
      TEST_RUNNER_NF_OUT=/tmp/tay perl -e 'alarm 1080; exec @ARGV' xcodebuild test -project Tools/DungThu/DungThu.xcodeproj -scheme Tay -destination "id=$D" -derivedDataPath /tmp/dt -only-testing:Tay/Tay/$t > /tmp/tay/$t.log 2>&1 && { kill $GAC 2>/dev/null; break; }
      kill $GAC 2>/dev/null; if [ -f /tmp/dung ] && [ $lan = 1 ]; then echo "$t: máy giả lập đứng, khởi động lại"; cp /tmp/tay/$t.log /tmp/tay/$t-hong.log; xcrun simctl shutdown $D; xcrun simctl boot $D; xcrun simctl bootstatus $D -b > /dev/null; sleep 40; continue; fi
      echo "$t chua dat"; grep -qE 'Failed to initialize for UI testing|Error received: Connection interrupted' /tmp/tay/$t.log || break; cp /tmp/tay/$t.log /tmp/tay/$t-hong.log      # chỉ thử lại khi chính bộ thử không mở được hoặc bị đứt giữa chừng
    done
    grep -q 'TEST SUCCEEDED' /tmp/tay/$t.log || HONG=1
    grep -E '^TAY|error:|TEST (SUCC|FAIL)' /tmp/tay/$t.log | sort -u | head -14; echo "$t $(( $(date +%s) - NOW )) giay"
  done; kill $CANH 2>/dev/null ;;
esac
cp ~/Library/Logs/DiagnosticReports/NangFilm* /tmp/man/ 2>/dev/null; ls /tmp/man | grep -i ips; exit ${HONG:-0}     # bài chạm hỏng thì việc này phải báo đỏ
