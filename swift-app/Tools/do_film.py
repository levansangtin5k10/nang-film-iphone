# Đo dấu vết "ảnh film" trên một nhóm ảnh: python3 do_film.py <thư mục hoặc mẫu tên> [...]. Mọi ảnh đưa về cùng cỡ rồi mới so.
import glob, os, sys
import numpy as np
from PIL import Image
Image.MAX_IMAGE_PIXELS = None
CANH = 600          # cạnh ngắn khi đo

def lab(c):
    c = c / 255.; l = np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
    x = l @ np.array([[.4124, .3576, .1805], [.2126, .7152, .0722], [.0193, .1192, .9505]]).T / np.array([.9505, 1, 1.089])
    t = np.where(x > .008856, np.cbrt(x), 7.787 * x + 16 / 116); return np.stack([116 * t[..., 1] - 16, 500 * (t[..., 0] - t[..., 1]), 200 * (t[..., 1] - t[..., 2])], -1)
def hop(a, r):
    # trung bình trượt cửa sổ 2r+1
    for ax in (0, 1):
        p = np.pad(a, [(r + 1, r) if i == ax else (0, 0) for i in range(a.ndim)], mode='edge'); c = np.cumsum(p, ax, dtype=np.float64); n = 2 * r + 1
        a = (np.take(c, range(n, c.shape[ax]), ax) - np.take(c, range(0, c.shape[ax] - n), ax)) / n
    return a

def do(im, canh=CANH):
    im = im.convert('RGB'); w, h = im.size; im = im.crop((int(w * .04), int(h * .04), int(w * .96), int(h * .96)))      # bỏ mép film
    k = canh / min(im.size); im = im.resize((round(im.width * k), round(im.height * k)), Image.LANCZOS) if k < 1 else im
    a = np.asarray(im).astype(np.float64); B = lab(a); L = B[..., 0]; y = a @ np.array([.299, .587, .114]); r = {}
    q = np.percentile(L, [.5, 5, 50, 95, 99.5]); r['den'] = q[0]; r['toi5'] = q[1]; r['giua'] = q[2]; r['sang95'] = q[3]; r['trang'] = q[4]
    r['%toi'] = (L < 20).mean() * 100; r['%chay'] = (a.min(-1) >= 252).mean() * 100
    for t, m in (('T', L <= np.percentile(L, 5)), ('S', (L >= np.percentile(L, 95)) & (np.hypot(B[..., 1], B[..., 2]) < 25))):
        if m.sum() > 50: r['a' + t], r['b' + t] = np.median(B[..., 1][m]), np.median(B[..., 2][m])
    C = np.hypot(B[..., 1], B[..., 2]); r['mau50'], r['mau95'] = np.percentile(C, 50), np.percentile(C, 95)
    # độ gắt: năng lượng chi tiết nhỏ so với chi tiết vừa
    d1, d2, d3 = y - hop(y, 1), hop(y, 1) - hop(y, 3), hop(y, 3) - hop(y, 9); r['gat'] = d1.std() / d2.std(); r['vua'] = d2.std() / d3.std()
    # mép: chuyển từ tối sang sáng trong bao nhiêu điểm ảnh, và vượt quá (viền sáng do làm nét)
    M, V = [], []
    for x in (y, y.T):
        g = np.abs(x[:, 2:] - x[:, :-2]) / 2; th = max(18, np.percentile(g, 99.3)); I, J = np.where(g > th); J += 1; ok = (J > 12) & (J < x.shape[1] - 13); I, J = I[ok], J[ok]
        if len(I) > 3000: s = np.random.RandomState(0).choice(len(I), 3000, False); I, J = I[s], J[s]
        for i, j in zip(I, J):
            if g[i, j - 1] < g[i, j - 2] or g[i, j - 1] < g[i, min(j, g.shape[1] - 1)]: continue
            p = x[i, j - 12:j + 13]; p = p if p[14] > p[10] else p[::-1]; lo, hi = np.median(p[:7]), np.median(p[-7:])
            if hi - lo < 50 or p[:7].std() > 8 or p[-7:].std() > 8: continue
            n = (p - lo) / (hi - lo); u = np.interp([.1, .9], np.maximum.accumulate(n[4:21]), np.arange(17)); M.append(u[1] - u[0]); V.append(max(n[13:19].max() - 1, 0) + max(-n[6:12].min(), 0))
    if len(M) > 20: r['mep'] = np.median(M); r['vien'] = np.median(V) * 100
    # hạt ở vùng phẳng theo độ sáng
    nen = hop(y, 6); pha = hop(np.abs(hop(y, 2) - nen), 6) < 2.2; e = a - np.stack([hop(a[..., i], 4) for i in range(3)], -1); ey = e @ np.array([.299, .587, .114])
    for t, l, u in (('hT', 12, 60), ('hG', 80, 170), ('hS', 190, 240)):
        m = pha & (nen > l) & (nen < u)
        if m.sum() > 1500:
            r[t] = ey[m].std()
            if t == 'hG':
                s = ey[:, :-1] * ey[:, 1:]; r['kt'] = s[m[:, 1:]].mean() / ey[m].var(); r['hmau'] = (e[..., 0] - e[..., 2])[m].std() / ey[m].std(); r['kt2'] = (ey[:, :-2] * ey[:, 2:])[m[:, 2:]].mean() / ey[m].var()
    return r

COT = ['den', 'toi5', 'giua', 'sang95', 'trang', '%toi', '%chay', 'aT', 'bT', 'aS', 'bS', 'mau50', 'mau95', 'gat', 'vua', 'mep', 'vien', 'hT', 'hG', 'hS', 'kt', 'kt2', 'hmau']
if __name__ == '__main__':
    print(f'{"":14}' + ' '.join(f'{c:>6}' for c in COT))
    for p in sys.argv[1:]:
        F = sorted(glob.glob(p + '/*.jpg' if os.path.isdir(p) else p)); R = [do(Image.open(f)) for f in F]
        print(f'{os.path.basename(p)[-13:]:14}' + ' '.join(f'{np.median(v):6.2f}' if (v := [x[c] for x in R if c in x]) else '     -' for c in COT), len(F))
