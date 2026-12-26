"""Cắt bản thu máy ảnh cơ thành các tiếng rời cho kiểu chụp Máy phim (NangFilm/Resources/tieng_may.wav).
Gạt cần và chụp: Zenit TTL, freesound.org/s/795797. Nấc xoay núm: Nikon FM2, freesound.org/s/412546, tác giả hmilleo.
Cả hai giấy phép CC0 (dùng tự do, kể cả trong app bán).
Chạy: python3 Tools/tieng_may.py <bản thu gạt và chụp> <bản thu xoay núm>   (cần ffmpeg và numpy). In ra bảng vị trí để chép vào Clack.cuts."""
import subprocess, sys, wave
from pathlib import Path
import numpy as np
R = 44100
def read(p):
    raw = subprocess.run(['ffmpeg', '-nostdin', '-v', 'error', '-i', p, '-af', 'highpass=f=90,highpass=f=90', '-ac', '1', '-ar', str(R), '-f', 'f32le', '-'], capture_output=True, check=True).stdout
    return np.frombuffer(raw, 'f4')
main, dial = read(sys.argv[1]), read(sys.argv[2])
SHOT, WIND = (.5, .97), (.45, .92)      # chỗ bắt đầu nén và mức to nhất
# tên, bản thu, từ giây, tới giây, khuếch đại, mức nén, độ dài tắt dần
cuts = [(f'tick{i}', dial, t - .006, t + .055, 3.4, WIND, .012) for i, t in enumerate([.7175, .967, 1.750, 2.683, 3.142])]
cuts += [(f'cog{i}', main, 1.0035 + i * .0212, 1.0035 + (i + 1) * .0212 + .004, 3.0, WIND, .004) for i in range(12)]      # mỗi nấc là ba răng bánh cóc
cuts += [('lock', main, 1.199, 1.262, 5.2, WIND, .02), ('stroke', main, .985, 1.600, 3.0, WIND, .03), ('back', main, 1.410, 1.600, 3.0, WIND, .03)]
cuts += [('fire', main, 2.436, 2.760, 3.2, SHOT, .05), ('open', main, 2.436, 2.575, 3.2, SHOT, .03), ('shut', main, 2.608, 2.760, 6.5, SHOT, .05)]
out, at = [], 0
for name, x, a, b, gain, (knee, top), fade in cuts:
    s = x[int(a * R):int(b * R)] * gain
    s = np.where(np.abs(s) > knee, np.sign(s) * (knee + (top - knee) * np.tanh((np.abs(s) - knee) / (top - knee))), s)      # nén êm phần đỉnh để loa nhỏ kêu to mà không rè
    n, m = int(.001 * R), min(len(s) // 3, int(fade * R)); s = s.copy(); s[:n] *= np.linspace(0, 1, n); s[-m:] *= np.linspace(1, 0, m) ** 2
    print(f'"{name}": ({at}, {len(s)}),', end=' '); out.append(s); at += len(s)
print()
f = Path(__file__).resolve().parent.parent / 'NangFilm/Resources/tieng_may.wav'
with wave.open(str(f), 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((np.concatenate(out) * 32767).astype('<i2').tobytes())
print(f, f.stat().st_size)
