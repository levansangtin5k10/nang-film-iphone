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
for f in sorted(os.listdir(a)):
    # nút Tự động: bốn kiểu
    n, e = os.path.splitext(f)
    if e.lower() in ('.jpg', '.dng', '.nef', '.cr2', '.arw'):
        for i in range(4): J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_td{i}.png', 'scene': True, 'beauty': i, 'side': 800, 'p': {'date': i == 0}})
for n, c, k in (('raw0', 'nang', [.3, .15]), ('raw3', 'he98', [.4, .6]), ('neon1', 'dem', [.55, .4]), ('selfie1', 'nang', [.35, .1]), ('chandung0', 'nang', [.35, .2])):
    # xem ở mức 100%: độ nét và hạt film của ảnh lưu đủ độ phân giải
    for f in os.listdir(a):
        if f.startswith(n + '.'):
            J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_1zoom.png', 'look': 'goc', 'p': goc, 'side': 6000, 'crop': k})
            J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_2zoom.png', 'cam': c, 'auto': True, 'p': {'dust': 0}, 'side': 6000, 'crop': k})
for f in sorted(os.listdir(a)):
    # xóa phông
    n, e = os.path.splitext(f)
    if n.startswith(('xe', 'cuoi', 'treem', 'selfie', 'danglong', 'chandung', 'pho', 'neon0', 'cho', 'caphe', 'denxa', 'choden', 'xedap', 'cheo', 'ngoi', 'tocxoan', 'hangrao')) and e == '.jpg':
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mo0.png', 'look': 'goc', 'scene': True, 'p': dict(goc, bo=.6)})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mo1.png', 'cam': 'nang', 'auto': True, 'p': {'dust': 0, 'bo': .6, 'date': False}, 'matte': f'{o}/{n}_matte.png'})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mozoom.png', 'look': 'goc', 'scene': True, 'p': dict(goc, bo=.6), 'side': 6000, 'crop': [.3, .1]})
for i in (0, 7, 8, 2, 1, 3, 4, 5, 6, 9, 10):
    # từng ống kính của mục Xóa phông
    for n in ('danglong0', 'pho0', 'neon0', 'cho0', 'danglong1', 'caphe0', 'chandung0', 'xe1', 'treem0'):
        if os.path.exists(f'{a}/{n}.jpg'): J.append({'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_ong{i}.png', 'look': 'goc', 'scene': True, 'p': dict(goc, bo=.75, bl=i)})
# mở khẩu hết cỡ, và lấy nét vào vật ở xa để vật gần mờ phía trước
for n, p in (('pho0', dict(bo=1, bl=1)), ('dem0', dict(bo=.9, bl=1)), ('dem0', dict(bo=.8, bl=0)), ('danglong0', dict(bo=1, bl=0)), ('raw1', dict(bo=.8, bx=.5, by=.35)), ('raw4', dict(bo=.8)), ('caphe1', dict(bo=.75, bl=3)), ('pho0', dict(bo=.8, bl=0, bx=.5, by=.6)), ('chandung0', dict(bo=.8, bl=2)), ('hoa1', dict(bo=.8, bl=2, bx=.45, by=.45)), ('hoa0', dict(bo=.8, bl=1)), ('hoa1', dict(bo=.75, bl=0)), ('pho1', dict(bo=.8, bx=.5, by=.6)), ('caphe0', dict(bo=1))):
    f = next((f'{a}/{n}{e}' for e in ('.jpg', '.dng', '.nef', '.cr2', '.arw') if os.path.exists(f'{a}/{n}{e}')), None)
    if f: J.append({'in': f, 'out': f"{o}/{n}_mok{p.get('bl', 9)}.png", 'look': 'goc', 'scene': True, 'p': dict(goc, **p), **({'matte': f'{o}/{n}_matte.png'} if n.startswith(('hoa', 'raw4')) else {})})
for f in sorted(os.listdir(a)):
    # lưu đủ độ phân giải, có ngày và có xoay nghiêng
    n, e = os.path.splitext(f)
    if n in ('raw0', 'raw1', 'pho0'): J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_xuat.png', 'scene': True, 'beauty': 0, 'export': True, 'p': {'ang': .1 if n == 'raw1' else 0}})
mau = os.path.join(here, '../NangFilm/Resources/mau.jpg')
for t in json.load(open(f'{here}/web.json')):
    J.append({'in': mau if t['img'] == 'mau' else f"{here}/{t['img']}", 'out': f"{o}/web_{t['id']}.png", 'p': t['p'], 'space': 'srgb', 'side': 600})
# ảnh có kèm bản đồ độ gần: nửa trái (trước khi xoay) gần, nửa phải xa. Nửa gần phải nét.
for r, q in ((1, [.25, .5]), (6, [.5, .25])):
    J.append({'in': mau, 'depth': r, 'out': f'{o}/gan{r}.png', 'look': 'goc', 'p': dict(goc, bo=.8, bx=q[0], by=q[1])})
# xóa mụn: trước và sau, cắt sát mặt
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e == '.jpg' and n.startswith(('munthat', 'chandung', 'caphe0', 'danglong1', 'selfie')):
        for k in (0, 1): J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mun{k}.png', 'look': 'goc', 'scene': True, 'side': 2400, 'mat': True, 'p': dict(goc, heal=k)})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_muntd.png', 'scene': True, 'beauty': 0, 'side': 2400, 'mat': True, 'p': {'date': False}})
# phố đêm: màu Đêm Ngọc
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e == '.jpg' and n.startswith(('pho', 'neon', 'dem')): J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_moL3.png', 'look': 'demngoc', 'auto': True, 'scene': True, 'side': 1000, 'p': {'date': False, 'dust': 0, 'lks': 0, 'amt': .85, 'neg': .35, 'bo': .6}})
# Tự động kèm xóa phông, và ba màu film mới
for f in sorted(os.listdir(a)):
    n, e = os.path.splitext(f)
    if e == '.jpg' and n.startswith(('chandung', 'caphe', 'danglong1', 'treem', 'selfie', 'cho0', 'hoa', 'doan', 'meo', 'xe', 'cuoi')):
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_motd.png', 'scene': True, 'beauty': 0, 'side': 1200, 'p': {'date': False, 'bo': .4}, **({'matte': f'{o}/{n}_matte.png'} if n.startswith('hoanghon') else {})})
        for i, l in enumerate(('nangtat', 'rungngoc', 'lamchieu')): J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_moL{i}.png', 'look': l, 'auto': True, 'scene': True, 'side': 800, 'p': {'date': False, 'dust': 0, 'lks': 0, 'bo': .7}})
# mọi màu film trên vài ảnh khác hẳn nhau, để soi màu nào còn yếu
for n in ('caphe0', 'hoa1', 'pho0', 'xe1', 'khinhkhi0', 'treem0', 'cho0'):
    if os.path.exists(f'{a}/{n}.jpg'):
        for l in json.load(open(os.path.join(here, '../NangFilm/Resources/looks.json'))): J.append({'in': f'{a}/{n}.jpg', 'out': f"{o}/{n}_F{l['id']}.png", 'look': l['id'], 'auto': True, 'side': 480, 'p': {'date': False, 'dust': 0, 'lks': 0}})
LA = ('cogai', 'ongcu', 'dachau', 'embe', 'giadinh', 'nguoitrong', 'bacsi', 'dem', 'chobuoitoi', 'monan', 'phongkhach', 'hoa', 'cho', 'damcuoi', 'toanthan', 'aodai', 'nonla', 'capdoi', 'kinh', 'mu', 'nhayday', 'xemay', 'meoden', 'chim', 'caycanh', 'trasua', 'banhmi', 'dandan', 'bongtoi', 'tocbay', 'giuong', 'bepnha', 'banlam', 'sofa', 'banan', 'phongngu', 'saula', 'saurao', 'cotden', 'tuacay', 'bancong', 'luoirao', 'bongbay', 'nenlua', 'ochemua', 'longchim', 'xedap2', 'maiqua', 'phobo', 'nhan', 'oto', 'tiecuoi', 'bohoa', 'chonha', 'nhomban', 'xichlo', 'karaoke', 'hoanghon', 'chosap', 'embe2', 'xemay2', 'nhang', 'tuyet', 'thuycung', 'mua2', 'chuadai', 'thapnen', 'tranh', 'hoaluoi', 'conga', 'suoi', 'bep2', 'thuvien', 'guitar2', 'hoasen', 'banco', 'giaythe', 'canhsat', 'tiemtoc', 'bongro', 'maybay', 'ongnoi', 'banhkem', 'cafe2', 'quanbar', 'ghe2', 'nhahang', 'banhoc', 'cuaso', 'sieuthi', 'dentha', 'denday', 'quandem', 'tiecnuong', 'nhaga', 'hanhlang', 'cauthang', 'bantra', 'selfie2', 'meme', 'cuahang', 'xeom', 'congvien2', 'dulich', 'anhlop', 'canhla', 'nhomban2', 'anhcu2', 'banrong', 'cuoingoai', 'bongbong2', 'chocv', 'hoatao')     # bộ ảnh lạ: chỉ để chấm, không chỉnh theo
if os.environ.get('LA'):
    J = []
    for f in sorted(os.listdir(a)):
        n, e = os.path.splitext(f)
        if e != '.jpg' or not n.startswith(LA): continue
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_0goc.png', 'look': 'goc', 'p': goc})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mo0.png', 'look': 'goc', 'scene': True, 'p': dict(goc, bo=.6), 'matte': f'{o}/{n}_matte.png'})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_mozoom.png', 'look': 'goc', 'scene': True, 'p': dict(goc, bo=.6), 'side': 6000, 'crop': [.3, .1]})
        J.append({'in': f'{a}/{f}', 'out': f'{o}/{n}_motd.png', 'scene': True, 'beauty': 0, 'side': 1200, 'p': {'date': False, 'bo': .4}})
    if os.environ.get('PHONG'):     # căn phòng, bàn ghế, không có người: vùng nét phải đủ dày, đồ trắng không được thành bong bóng
        P = [f'{n}{i}' for n in ('giuong', 'phongngu', 'bepnha', 'banlam', 'sofa', 'banan', 'banhmi', 'dandan', 'trasua', 'meoden', 'caycanh') for i in (0, 1)]
        J = [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_{t}.png', 'side': 1200, 'scene': True, 'look': 'goc', **k} for n in P if os.path.exists(f'{a}/{n}.jpg') for t, k in (
            ('0goc', dict(p=goc)), ('ong0', dict(p=dict(goc, bo=.42))), ('ong1', dict(p=dict(goc, bo=.42, bl=1))), ('ongcham', dict(p=dict(goc, bo=.42, bl=1, bx=.5, by=.75))))]
        # chạm lấy nét vào vật mảnh ở gần (ống hút, lưng ghế, ghế quầy): vật đó phải nét, viền không nhòe (ảnh quán của Sang, bản 405)
        J += [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_ongtay{'' if (n, x) != ('banan0', .57) else 'ly'}.png', 'side': 1200, 'scene': True, 'look': 'goc', 'p': dict(goc, bo=.55, bl=1, bx=x, by=y)}
              for n, x, y in (('trasua0', .42, .32), ('banan0', .12, .62), ('bepnha1', .76, .78), ('banan0', .57, .66)) if os.path.exists(f'{a}/{n}.jpg')]
    elif os.environ.get('ONG'):     # soi bong bóng trên ảnh ngoài trời nhiều lá (các ảnh này đã dùng để chỉnh, không còn là ảnh lạ)
        K = [f'{n}{i}' for n in ('dandan', 'trasua', 'meoden', 'hoahong', 'caycanh', 'aodai', 'chochay', 'dachau', 'rung', 'tocbay', 'mu', 'nonla', 'kinh', 'tocnang', 'gainang') for i in (0, 1)]
        J = [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_{t}.png', 'side': 1200, 'scene': True, **k} for n in K if os.path.exists(f'{a}/{n}.jpg') for t, k in (
            ('0goc', dict(look='goc', p=goc)), ('ong1', dict(look='goc', p=dict(goc, bo=.4, bl=1))), ('ongmax1', dict(look='goc', p=dict(goc, bo=.7, bl=1))), ('ong0', dict(look='goc', p=dict(goc, bo=.4), matte=f'{o}/{n}_matte.png')),
            ('phim1', dict(look='hanoi', p=dict(goc, bo=.4, bl=1, amt=.85, grain=.18))), ('motd', dict(beauty=0, p={'date': False, 'bo': .4})))]
        if os.environ.get('BOH'):     # thử độ chói đốm: cùng ảnh, Tròn mềm ở mức Tự động, đổi boh
            J = [j for j in J if j['out'].endswith(('_0goc.png', '_ong0.png'))] + [dict(j, out=j['out'].replace('_ong0', f'_ongb{int(b * 100)}'), p=dict(j['p'], boh=b)) for j in J if j['out'].endswith('_ong0.png') for b in (.65, .8)]
            for j in J: j.pop('matte', None) if '_ongb' in j['out'] else None
    json.dump(J, sys.stdout); sys.exit()
mo = lambda j: any(k in j['out'] for k in ('_mo', '_ong', '_mun', '/gan'))
if len(sys.argv) > 3: J = sorted((j for j in J if mo(j) == (sys.argv[3] == 'mo')), key=lambda j: '_F' not in j['out'])     # phần xóa phông dựng trước để xem sớm
if os.environ.get('NHANH'):     # bộ rút gọn cho máy Intel
    it = ('caphe0', 'caphe1', 'danglong0', 'danglong1', 'cuoi0', 'cuoi1', 'xe1', 'chandung20', 'chandung21', 'pho0', 'treem0', 'cho0', 'doan0', 'selfie0', 'denxa0', 'denxa1', 'choden0', 'choden1', 'xedap0', 'xedap1', 'cheo0', 'cheo1', 'ngoi0', 'ngoi1', 'tocxoan0', 'tocxoan1', 'hangrao0', 'hangrao1')
    J = [j for j in J if '/gan' in j['out'] or (os.path.basename(j['in']).split('.')[0] in it and any(j['out'].endswith(f'_{k}.png') for k in ('mo0', 'mo1', 'mozoom', 'motd', 'ong0', 'ong8', 'ong9')))]
if os.environ.get('ONG'):     # soi đủ 11 ống kính, và phông chuẩn của mọi ảnh để dò lỗi mới
    have = lambda n: os.path.exists(f'{a}/{n}.jpg')
    J = [j for j in J if j['out'].endswith('_mo0.png')]
    LX = [f'{n}{i}' for n in ('laxanh', 'duoitan', 'congvien') for i in (0, 1)]
    J += [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_{t}.png', 'side': 1000, 'scene': True, **k} for n in LX if have(n) for t, k in (
        ('0goc', dict(look='goc', p=goc)), ('ong0', dict(look='goc', p=dict(goc, bo=.4), matte=f'{o}/{n}_matte.png')), ('ong1', dict(look='goc', p=dict(goc, bo=.4, bl=1))), ('ongmax1', dict(look='goc', p=dict(goc, bo=.7, bl=1))), ('ong2', dict(look='goc', p=dict(goc, bo=.6, bl=2))))]
    J += [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_motd.png', 'side': 1000, 'scene': True, 'beauty': 0, 'p': {'date': False, 'bo': .4}} for n in LX + ['caphe0', 'caphe1', 'chandung20', 'cuoi0', 'cuoi1', 'treem0', 'xe1', 'pho0', 'ngoi0', 'ngoi1', 'choden0', 'danglong0', 'xedap0', 'xedap1', 'selfie0', 'tocxoan0'] if have(n)]
    J += [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_ong{i}.png', 'look': 'goc', 'scene': True, 'side': 1000, 'p': dict(goc, bo=.8, bl=i)} for n in ('pho0', 'caphe1', 'xe1', 'treem0', 'danglong1', 'choden0') if have(n) for i in (0, 7, 8, 1, 2, 3, 4, 5, 6, 9, 10)]
    J += [{'in': f'{a}/{n}.jpg', 'out': f'{o}/{n}_ongmax{i}.png', 'look': 'goc', 'scene': True, 'side': 1000, 'p': dict(goc, bo=1, bl=i)} for n in ('caphe1', 'ngoi0', 'ngoi1', 'choden1', 'cuoi1', 'chandung21') if have(n) for i in (0, 1)]
json.dump(J, sys.stdout)
