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
def body(x):
    """Bản thu dồn gần hết sức vào tiếng xì trên 5 kHz, loa iPhone phát ra nghe mỏng và nhỏ. Dời sức về 700 tới 4000 Hz, vùng loa nhỏ kêu to nhất và tai nghe rõ nhất."""
    X = np.fft.rfft(x); f = np.maximum(np.fft.rfftfreq(len(x), 1 / R), 1); o = np.log2(f / 1500)
    g = 11 * np.exp(-(o / 1.1) ** 2) - 6 / (1 + (6500 / f) ** 4) - 24 / (1 + (f / 260) ** 4)      # dB
    return np.fft.irfft(X * 10 ** (g / 20), len(x))
def squeeze(x, much, top, crest):
    """Kéo phần đuôi yếu lên gần cú đập, rồi nén êm cho tới khi đỉnh chỉ còn cao hơn mức trung bình `crest` dB: càng thấp nghe càng to."""
    n = int(.004 * R); e = np.sqrt(np.convolve(x ** 2, np.hanning(n) / np.hanning(n).sum(), 'same')); m = e.max()
    x = x / m * (np.maximum(e, m * .03) / m) ** -much
    for drive in np.geomspace(.2, 12, 60):
        y = np.tanh(x * drive); y /= np.abs(y).max()
        if -20 * np.log10(y.std()) <= crest: break
    return y * top
main, dial = body(main), body(dial)
# tên, bản thu, từ giây, tới giây, mức to so với tiếng chụp, mức kéo đuôi, độ nén, độ dài tắt dần
cuts = [(f'tick{i}', dial, t - .006, t + .055, .85, .1, 12.5, .012) for i, t in enumerate([.7175, .967, 1.750, 2.683, 3.142])]
cuts += [(f'cog{i}', main, 1.0035 + i * .0212, 1.0035 + (i + 1) * .0212 + .004, .6, 0, 11, .004) for i in range(12)]      # mỗi nấc là ba răng bánh cóc
cuts += [('lock', main, 1.199, 1.262, .9, .1, 11.5, .02), ('stroke', main, .985, 1.600, .97, .1, 14.5, .03), ('back', main, 1.410, 1.600, .97, .1, 13.5, .03)]
cuts += [('fire', main, 2.436, 2.760, .98, .12, 11.5, .05), ('open', main, 2.436, 2.575, .98, .12, 11, .03), ('shut', main, 2.608, 2.760, .98, .12, 11.5, .05)]
out, at = [], 0
for name, x, a, b, top, much, crest, fade in cuts:
    s = squeeze(x[int(a * R):int(b * R)], much, top, crest)
    n, m = int(.001 * R), min(len(s) // 3, int(fade * R)); s = s.copy(); s[:n] *= np.linspace(0, 1, n); s[-m:] *= np.linspace(1, 0, m) ** 2
    print(f'"{name}": ({at}, {len(s)}),', end=' '); out.append(s); at += len(s)
print()
f = Path(__file__).resolve().parent.parent / 'NangFilm/Resources/tieng_may.wav'
with wave.open(str(f), 'wb') as w: w.setnchannels(1); w.setsampwidth(2); w.setframerate(R); w.writeframes((np.concatenate(out) * 32767).astype('<i2').tobytes())
print(f, f.stat().st_size)
