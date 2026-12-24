# Kiểm tra bản dịch: mọi chữ tiếng Việt trong code và tên màu film phải có trong en.lproj, rồi chép danh sách sang vi.lproj.
# Dùng: python3 Tools/ngon_ngu.py (dừng với lỗi nếu thiếu hoặc sai chỗ điền số)
import glob, json, os, re, sys
R = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../NangFilm')
S = r'"((?:[^"\\]|\\.)*)"'
en = dict(re.findall(S + r'\s*=\s*' + S + ';', open(f'{R}/Resources/en.lproj/Localizable.strings', encoding='utf-8').read()))
need = {x['n'] for f in ('looks', 'cams') for x in json.load(open(f'{R}/Resources/{f}.json', encoding='utf-8'))}
for f in glob.glob(f'{R}/*/*.swift'):
    for line in open(f, encoding='utf-8'):
        if 'print(' in line or 'folding(' in line: continue     # dòng ghi nhật ký, dòng bỏ dấu tên film
        code = re.sub(r'(^|\s)//.*', '', line)
        need |= {m for m in re.findall(S, code) if re.search('[À-ỹđĐ]', m)}
bad = [f'thiếu bản dịch: {k}' for k in sorted(need - set(en))]
bad += [f'sai chỗ điền: {k}' for k, v in en.items() if re.findall(r'%[-+.\dl]*[@dfx]', k) != re.findall(r'%[-+.\dl]*[@dfx]', v)]
if bad: sys.exit('\n'.join(bad))
os.makedirs(f'{R}/Resources/vi.lproj', exist_ok=True)
open(f'{R}/Resources/vi.lproj/Localizable.strings', 'w', encoding='utf-8').write(''.join(f'"{k}" = "{k}";\n' for k in en))
print(len(en), 'câu, đủ bản dịch')
