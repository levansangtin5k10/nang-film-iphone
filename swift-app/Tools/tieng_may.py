"""Cắt bản thu máy ảnh cơ thành các tiếng rời cho kiểu chụp Máy phim (NangFilm/Resources/tieng_may.wav).
Nguồn: freesound.org/s/412546, tác giả hmilleo, giấy phép CC0 (dùng tự do, kể cả trong app bán).
Chạy: python3 Tools/tieng_may.py <bản thu>   (cần ffmpeg và numpy). In ra bảng vị trí để chép vào Clack.cuts."""
import subprocess, sys, wave
from pathlib import Path
import numpy as np
R = 44100
raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', sys.argv[1], '-af', 'highpass=f=90,highpass=f=90', '-ac', '1', '-ar', str(R), '-f', 'f32le', '-'], capture_output=True, check=True).stdout
x = np.frombuffer(raw, 'f4')
turns = [3.676, 3.735, 3.779, 3.812, 3.850, 3.912, 3.946, 3.981, 4.036, 4.076, 4.130, 4.161, 4.200]      # từng nấc bánh cóc trong một lần gạt
cuts = [(f'tick{i}', t - .006, t + .055, 3.2) for i, t in enumerate([.7175, .967, 1.750, 2.683, 3.142])]
cuts += [(f'cog{i}', a, b + .004, 3.4) for i, (a, b) in enumerate(zip(turns, turns[1:]))]
cuts += [('stroke', 3.670, 4.205, 3.4), ('lock', 4.715, 4.820, 4.2), ('back', 4.515, 4.690, 3.4)]
cuts += [('fire', 5.495, 5.900, 1.5), ('open', 5.495, 5.568, 1.5), ('shut', 5.568, 5.900, 1.5)]
top = np.abs(x[int(5.4 * R):int(5.9 * R)]).max(); out, at = [], 0
for name, a, b, gain in cuts:
    s = x[int(a * R):int(b * R)] / top * gain
    s = np.where(np.abs(s) > .6, np.sign(s) * (.6 + .38 * np.tanh((np.abs(s) - .6) / .38)), s)      # nén êm phần đỉnh để loa nhỏ kêu to mà không rè
    n, m = int(.0015 * R), min(len(s) // 3, int((.09 if name in ('fire', 'shut') else .012) * R)); s = s.copy(); s[:n] *= np.linspace(0, 1, n); s[-m:] *= np.linspace(1, 0, m) ** 2
    print(f'"{name}": ({at}, {len(s)}),', end=' '); out.append(s); at += len(s)
print()
f = Path(__file__).resolve().parent.parent / 'NangFilm/Resources/tieng_may.wav'
with wave.open(str(f), 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((np.concatenate(out) * 32767).astype('<i2').tobytes())
print(f, f.stat().st_size)
