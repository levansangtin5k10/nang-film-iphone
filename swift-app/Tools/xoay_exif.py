# Làm ảnh dọc lưu kiểu máy ảnh: điểm ảnh xoay nằm ngang, kèm cờ xoay EXIF 6 để phần mềm dựng lại đứng.
import struct, subprocess, sys
src, out = sys.argv[1], sys.argv[2]
subprocess.run(["sips", "-r", "270", src, "--out", out], capture_output=True, check=True)
b = open(out, "rb").read()
tiff = b"MM\x00\x2a\x00\x00\x00\x08" + struct.pack(">H", 1) + struct.pack(">HHII", 0x0112, 3, 1, 6 << 16) + b"\x00\x00\x00\x00"
app1 = b"\xff\xe1" + struct.pack(">H", len(tiff) + 8) + b"Exif\x00\x00" + tiff
i = 2
while b[i] == 0xFF and b[i + 1] in (0xE0, 0xE1, 0xE2, 0xED, 0xEE):      # bỏ các đoạn đầu cũ (EXIF, ICC vẫn giữ nếu là E2)
    if b[i + 1] == 0xE2: break
    i += 2 + struct.unpack(">H", b[i + 2:i + 4])[0]
open(out, "wb").write(b[:2] + app1 + b[i:])
print(out, "gắn cờ xoay 6")
