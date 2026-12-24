# Danh sách ảnh cho nhánh màu film: ảnh gốc, bốn kiểu Tự động, và những màu film đang được sửa (viec_mau.py <ảnh> <kết quả>).
import json, os, sys
a, o = sys.argv[1:3]
SOI = ['ngay200', 'xanh200', 'cangay400', 'buipho400', 'vang200', 'chandung']
goc = dict(amt=0, neg=0, ana=0, shp=0, depth=0, grain=0, vig=0, hal=0, dust=0, lks=0, date=False)
J = []
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e.lower() not in ('.jpg', '.dng', '.nef', '.cr2', '.arw', '.heic'): continue
    p = f'{a}/{f}'
    J.append({'in': p, 'out': f'{o}/{n}_0goc.png', 'look': 'goc', 'scene': True, 'side': 900, 'p': goc, 'nhin': f'{o}/{n}_nguoi.png'})
    for i in range(4): J.append({'in': p, 'out': f'{o}/{n}_td{i}.png', 'scene': True, 'beauty': i, 'side': 900, 'p': {'date': False}})
    for l in SOI: J.append({'in': p, 'out': f'{o}/{n}_F{l}.png', 'look': l, 'auto': True, 'side': 900, 'p': {'date': False, 'dust': 0, 'lks': 0}})
json.dump(J, sys.stdout)
