# Danh sách ảnh cho nhánh màu film: ảnh gốc, bốn kiểu Tự động, và 10 máy ảnh (viec_mau.py <ảnh> <kết quả>).
import json, os, sys
a, o = sys.argv[1:3]
SOI = ['hophach', 'truthu']     # màu film vừa sửa, cần xem ảnh dựng thật
MAY = ['nang', 'dung', 'ky', 'he98', 'dem', 'bac', 'ccd', 'hn88', 'xua', 'rap']
VIEN = ['caphe0', 'phongay1', 'quanden0', 'nguoiviet0', 'pho1']     # xem khung "Viền phim"
MU = ['nang', 'dung', 'he98', 'dem', 'ccd', 'hn88']     # máy ảnh đem đoán mù
k = 0
goc = dict(amt=0, neg=0, ana=0, shp=0, depth=0, grain=0, vig=0, hal=0, dust=0, lks=0, date=False)
J = []
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e.lower() not in ('.jpg', '.dng', '.nef', '.cr2', '.arw', '.heic'): continue
    p = f'{a}/{f}'
    if os.environ.get('BO') == 'anh_mu':      # đoán mù: chỉ nút Đậm chất film, bỏ ngày và viền, cùng cỡ với ảnh quét
        J.append({'in': p, 'out': f'{o}/{n}_0goc.png', 'look': 'goc', 'scene': True, 'side': 1024, 'p': goc})
        J.append({'in': p, 'out': f'{o}/{n}_dc0.png', 'scene': True, 'film': 0, 'side': 1024, 'p': {'date': False, 'frame': 0}})
        c = 'nang' if n.startswith('muN') else 'dung' if n.startswith('muD') else 'dem' if n.startswith('muE') else MU[k % len(MU)]; k += 1      # đoán mù cho máy ảnh: mỗi ảnh một máy, xoay vòng; ảnh muN* chỉ máy Nắng (máy mặc định)
        J.append({'in': p, 'out': f'{o}/{n}_M{c}.png', 'cam': c, 'auto': True, 'side': 1024, 'p': {'date': False, 'frame': 0}})
        J.append({'in': p, 'out': f'{o}/{n}_T{(k - 1) % 3}.png', 'scene': True, 'beauty': (k - 1) % 3, 'side': 1024, 'p': {'date': False, 'frame': 0}}); continue     # đoán mù cho nút Tự động: lần bấm 1 đến 3 xoay vòng
    J.append({'in': p, 'out': f'{o}/{n}_0goc.png', 'look': 'goc', 'scene': True, 'side': 900, 'p': goc, 'nhin': f'{o}/{n}_nguoi.png'})
    for i in range(2): J.append({'in': p, 'out': f'{o}/{n}_dc{i}.png', 'scene': True, 'film': i, 'side': 900})      # nút Đậm chất film
    for i in range(5): J.append({'in': p, 'out': f'{o}/{n}_td{i}.png', 'scene': True, 'beauty': i, 'side': 900, 'p': {'date': False}})
    for l in SOI: J.append({'in': p, 'out': f'{o}/{n}_F{l}.png', 'look': l, 'auto': True, 'side': 600, 'p': {'date': False, 'dust': 0, 'lks': 0}})
    if n in VIEN: J.append({'in': p, 'out': f'{o}/{n}_vien.png', 'scene': True, 'beauty': 0, 'side': 900, 'p': {'date': False, 'frame': 5}})
    for c in MAY: J.append({'in': p, 'out': f'{o}/{n}_M{c}.png', 'cam': c, 'auto': True, 'side': 600, 'p': {'date': False}})
json.dump(J, sys.stdout)

