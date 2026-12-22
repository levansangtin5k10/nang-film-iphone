# Lập danh sách ảnh cần dựng: ảnh gốc, ảnh film tự cân sáng, và bộ kiểm tra khớp với bản web (web.json).
import json, os, sys
a, o = sys.argv[1:3]
here = os.path.dirname(os.path.abspath(__file__))
J = []
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e.lower() not in ('.jpg', '.dng', '.nef', '.cr2', '.arw', '.heic'): continue
    p = f'{a}/{f}'
    goc = dict(amt=0, neg=0, ana=0, shp=0, depth=0, grain=0, vig=0, hal=0, dust=0, lks=0, date=False)
    J.append({'in': p, 'out': f'{o}/{n}_0goc.png', 'look': 'goc', 'p': goc})
    for c in ('nang', 'dem' if n.startswith(('dem', 'neon')) else 'hn88', 'ky'):
        J.append({'in': p, 'out': f'{o}/{n}_{c}.png', 'cam': c, 'auto': True, 'p': {'dust': 0.1}})
for n, c, k in (('raw0', 'nang', [.3, .15]), ('raw3', 'he98', [.4, .6]), ('neon1', 'dem', [.55, .4]), ('selfie1', 'nang', [.35, .1]), ('chandung0', 'nang', [.35, .2])):
    # xem ở mức 100%: độ nét và hạt film của ảnh lưu đủ độ phân giải
    for f in os.listdir(a):
        if f.startswith(n + '.'):
            J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_1zoom.png', 'look': 'goc', 'p': goc, 'side': 6000, 'crop': k})
            J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_2zoom.png', 'cam': c, 'auto': True, 'p': {'dust': 0}, 'side': 6000, 'crop': k})
mau = os.path.join(here, '../NangFilm/Resources/mau.jpg')
for t in json.load(open(f'{here}/web.json')):
    J.append({'in': mau if t['img'] == 'mau' else f"{here}/{t['img']}", 'out': f"{o}/web_{t['id']}.png", 'p': t['p'], 'space': 'srgb', 'side': 600})
json.dump(J, sys.stdout)
