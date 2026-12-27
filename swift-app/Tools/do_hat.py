# Đo hạt ở chỗ phẳng, theo từng mức sáng và từng cỡ đốm, để so ảnh app với bản quét phim thật.
#   python3 Tools/do_hat.py thu-muc-film thu-muc-app
# Mỗi dòng: mức sáng, số ảnh có chỗ phẳng ở mức đó, độ lệch chuẩn theo cỡ đốm từ mịn tới to, rồi tổng (15%, giữa, 85% các ảnh).
import glob, os, sys
import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter as g

MUC = [(20, 60), (60, 100), (100, 140), (140, 180), (180, 215), (215, 245)]


def do(f):
    im = Image.open(f).convert('L'); im.thumbnail((750, 750)); a = np.asarray(im).astype(np.float32)
    b = [a] + [g(a, s) for s in (.7, 1.4, 2.8, 5.6)]; d = [b[i] - b[i + 1] for i in range(4)]; nen = g(a, 3); o = []
    for i in range(0, a.shape[0] - 24, 12):
        for j in range(0, a.shape[1] - 24, 12):
            s = np.s_[i:i + 24, j:j + 24]; o.append((nen[s].mean(), nen[s].std(), *[x[s].std() for x in d]))
    o = np.array(o); r = []
    for lo, hi in MUC:
        q = o[(o[:, 0] > lo) & (o[:, 0] < hi) & (o[:, 1] < 1.6)]      # chỉ ô thật phẳng, không lẫn chi tiết cảnh
        r.append(np.median(q[:, 2:], 0) if len(q) >= 6 else [np.nan] * 4)
    return r


for thu_muc in sys.argv[1:]:
    A = np.array([do(f) for f in sorted(glob.glob(os.path.join(thu_muc, '*'))) if f.lower().endswith(('.jpg', '.png'))]); print(thu_muc)
    for k, m in enumerate(MUC):
        x = A[:, k]; x = x[~np.isnan(x[:, 0])]
        if len(x): print('  ', m, len(x), np.round(np.median(x, 0), 2), np.round(np.quantile(np.linalg.norm(x, axis=1), [.15, .5, .85]), 2))
