# Chấm điểm màu film trên ảnh dựng thật, thang 10: python3 cham_diem.py <thư mục ảnh> [<thư mục ảnh khác> ...] [--json ra.json]
# Mỗi mục đo bằng số trên cùng một bộ ảnh, đổi ra điểm theo mốc cố định ở MOC (không sửa mốc giữa hai bản, nếu sửa phải chấm lại cả hai).
import json, os, re, sys
import numpy as np
from PIL import Image

# mục: (giá trị được 10 điểm, giá trị được 0 điểm); giữa hai mốc thì chia đều
MOC = {'da': (4, 24), 'troi': (6, 46), 'cay': (6, 46), 'chay': (0.3, 5), 'tang': (0.9, 0.5), 'trang': (4, 24), 'hat': (1.5, 0.7), 'kieu': (12, 2)}
TEN = {'da': 'Màu da', 'canh': 'Trời và cây', 'sang': 'Sáng tối', 'trang': 'Cân bằng trắng', 'hat': 'Hạt film', 'kieu': 'Các kiểu Tự động khác nhau'}
MAY = ['Mnang', 'Mdung', 'Mhe98', 'Mdem', 'Mccd', 'Mhn88']      # bốn máy còn lại có khung hoặc đen trắng, không đo được bằng cách này
TD = ['td0', 'td1', 'td2', 'td3', 'td4']
BO = {'aodai1', 'meo1', 'chandungdem0', 'chandungdem1'}         # tranh vẽ và ảnh màu giả
P3 = np.array([[.48657, .26567, .19822], [.22897, .69174, .07929], [0, .04511, 1.04394]])

def diem(k, v): a, b = MOC[k]; return float(np.clip((v - b) / (a - b), 0, 1) * 10)
def lab(im):
    c = np.asarray(im) / 255.; l = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    x = l @ P3.T / np.array([.95046, 1, 1.08906]); t = np.where(x > .008856, np.cbrt(x), 7.787 * x + 16 / 116)
    return np.stack([116 * t[..., 1] - 16, 500 * (t[..., 0] - t[..., 1]), 200 * (t[..., 1] - t[..., 2])], -1)
def goc(a, m): b = a[m]; x, y = np.median(b[:, 1]), np.median(b[:, 2]); return np.degrees(np.arctan2(y, x)) % 360, np.hypot(x, y)
def lech(h, a, b=None):
    # góc h cách khoảng nằm giữa a và b bao nhiêu độ
    d = lambda x, y: abs((x - y + 180) % 360 - 180)
    if b is None: return d(h, a)
    lo, hi = min(a, b), max(a, b); return 0. if lo <= h <= hi else min(d(h, lo), d(h, hi))
def hop(a): H, W = a.shape; return a[:H // 2 * 2, :W // 2 * 2].reshape(H // 2, 2, W // 2, 2).mean((1, 3))
def minh(im): return np.asarray(im.convert('L')).astype(float)
def nhieu(im, phang, l0):
    # hạt ở vùng phẳng: độ gợn mức điểm ảnh, tách theo vùng tối, giữa, sáng
    y = minh(im); p = np.pad(y, 1, mode='edge'); mo = sum(p[1 + i:p.shape[0] - 1 + i, 1 + j:p.shape[1] - 1 + j] for i in (-1, 0, 1) for j in (-1, 0, 1)) / 9
    e = np.abs(y - mo); r = []
    for a, b in ((10, 60), (80, 170), (215, 248)):
        m = phang & (y > a) & (y < b); r.append(e[m].mean() if m.sum() > 400 else None)
    return r

def mat(D):
    F, cur = {}, None
    for l in open(D + 'log.txt'):
        m = re.match(r'  mat (\[.*?\]) loai', l)
        if m: cur = json.loads(m[1])
        m = re.match(r'(\S+)_0goc\.png', l)
        if m and cur is not None: F[m[1]] = cur
    return F

def cham(D, F, anh):
    R = {}
    for n in anh:
        g = Image.open(D + n + '_0goc.png').convert('RGB'); k = 600 / max(g.size); sz = (round(g.width * k), round(g.height * k)); gs = g.resize(sz, Image.BOX); A = lab(gs)
        H, W = A.shape[:2]; h = np.degrees(np.arctan2(A[..., 2], A[..., 1])) % 360; C = np.hypot(A[..., 1], A[..., 2]); L = A[..., 0]; sk = np.zeros((H, W), bool)
        for x, y, w, q in F.get(n, []):
            if q > .08: sk[int((y + .25 * q) * H):int((y + .8 * q) * H), int((x + .2 * w) * W):int((x + .8 * w) * W)] = 1
        sk &= ((h < 90) | (h > 345)) & (C > 8) & (L > 15)
        vung = {'troi': ((h > 225) & (h < 290) & (C > 14) & (L > 35), 272), 'cay': ((h > 100) & (h < 150) & (C > 14) & (L > 20), 132)}
        tr, xa = (L > 88) & (C < 5), (L > 35) & (L < 75) & (C < 4); a0 = np.asarray(gs); tam = {}
        for v in MAY + TD:
            f = f'{D}{n}_{v}.png'
            if not os.path.exists(f): continue
            im = Image.open(f).convert('RGB')
            if abs(im.width / im.height - W / H) > .012: continue
            s = im.resize(sz, Image.BOX); B = lab(s); a = np.asarray(s); r = R.setdefault(v, {k: [] for k in ('da', 'troi', 'cay', 'chay', 'tang', 'trang', 'hat')}); den = v == 'td4'or np.hypot(B[..., 1], B[..., 2]).mean() < 4
            if not den:
                if sk.sum() > 150: r['da'].append((n, lech(goc(B, sk)[0], 49)))
                for k, (m, t) in vung.items():
                    if m.mean() > .03:
                        hb, cb = goc(B, m)
                        if cb > 8: r[k].append((n, lech(hb, goc(A, m)[0], t)))      # đã phai gần hết màu thì không xét góc màu
                q = [np.hypot(*[np.median(B[..., j][m]) for j in (1, 2)]) for m, t in ((tr, .01), (xa, .02)) if m.mean() > t]
                if q: r['trang'].append((n, float(np.mean(q))))
                tam[v] = B
            moi = max(0, (a.min(-1) >= 250).mean() - (a0.min(-1) >= 250).mean()) + max(0, (a.max(-1) <= 6).mean() - (a0.max(-1) <= 6).mean())
            r['chay'].append((n, moi * 100)); dl = lambda z: np.percentile(z, 98) - np.percentile(z, 2); r['tang'].append((n, dl(B[..., 0]) / dl(L)))
            y0 = minh(g.resize(im.size, Image.BOX)); gx = np.abs(np.gradient(y0)[0]) + np.abs(np.gradient(y0)[1]); q = nhieu(im, gx < 2.5, y0)
            if q[1] and (q[0] or q[2]): r['hat'].append((n, q[1] / max(x for x in (q[0], q[2]) if x)))
        T = list(tam); mv = [t for t in T if t.startswith('td')]
        kc = [np.linalg.norm(tam[a] - tam[b], axis=-1).mean() for i, a in enumerate(mv) for b in mv[i + 1:]]
        if kc: R.setdefault('kieu', []).append((n, float(min(kc))))
    tb = lambda x: float(np.mean([v for _, v in x])) if x else None
    out = {}
    for v, r in R.items():
        if v == 'kieu': continue
        d = {k: (lambda t, k=k: None if t is None else diem(k, t))(tb(r[k])) for k in r}; gop = lambda *k: (lambda s: float(np.mean(s)) if s else None)([d[x] for x in k if d[x] is not None])
        out[v] = {'da': d['da'], 'canh': gop('troi', 'cay'), 'sang': gop('chay', 'tang'), 'trang': d['trang'], 'hat': d['hat']}
    nhom = {}
    for t, V in (('May anh', MAY), ('Tu dong', TD)):
        nhom[t] = {k: (lambda s: round(float(np.mean(s)), 1) if s else None)([out[v][k] for v in V if v in out and out[v][k] is not None]) for k in ('da', 'canh', 'sang', 'trang', 'hat')}
    kd = R.get('kieu', []); nhom['Tu dong']['kieu'] = round(float(np.mean([diem('kieu', x) for _, x in kd])), 1) if kd else None
    return nhom, out, R

if __name__ == '__main__':
    A = [a for a in sys.argv[1:] if not a.startswith('--')]; ra = A.pop() if '--json' in sys.argv else None; A = [a.rstrip('/') + '/' for a in A]
    F = {}
    for D in A[::-1]: F.update(mat(D))
    ten = lambda D: {f[:-9] for f in os.listdir(D) if f.endswith('_0goc.png')}
    chung = sorted(set.intersection(*map(ten, A)) - BO); nh = lambda D, n: np.asarray(Image.open(D + n + '_0goc.png').convert('RGB').resize((24, 24))).astype(float)
    chung = [n for n in chung if all(np.abs(nh(A[0], n) - nh(D, n)).mean() < 3 for D in A)]      # chỉ so những ảnh giống hệt nhau
    print(len(chung), 'ảnh chung:', ' '.join(chung)); K = {}
    for D in A:
        nhom, out, R = cham(D, F, chung); K[D] = {'nhom': nhom, 'kieu': out}; print('\n==', D)
        for t, r in nhom.items(): print(f'{t:8}', ' | '.join(f'{TEN[k]} {"chưa chấm" if v is None else v}' for k, v in r.items()))
        for v, r in out.items(): print(f'  {v:6}', ' '.join(f'{k} {"-" if x is None else round(x, 1)}' for k, x in r.items()))
    if ra: json.dump(K, open(ra, 'w'), ensure_ascii=False, indent=1)
