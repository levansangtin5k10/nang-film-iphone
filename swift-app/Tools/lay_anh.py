# Tải ảnh thử về máy build. Chỉ dùng để kiểm tra màu, không đưa vào app và không lưu trong kho mã.
# anh_thu.json: {"tim": {tên: câu tìm trên Wikimedia Commons}, "link": {tên: địa chỉ}, "raw": số file RAW}
import json, os, re, sys, time, urllib.error, urllib.parse, urllib.request

out, cfg = sys.argv[1], json.load(open(sys.argv[2]))
os.makedirs(out, exist_ok=True)
UA = {'User-Agent': 'photo-test-fetcher/1.0'}

def get(u, lan=6):
    for i in range(lan):
        try:
            b = urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=90).read()
            if b'too-busy' not in b[:400]: return b
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503) or i == lan - 1: raise
        time.sleep(15 * (i + 1))      # Commons hay báo bận: chờ lâu dần, đủ 6 lần
    return b

info = []
cu = f'{out}/nguon.json'
if os.path.exists(cu): info = json.load(open(cu))
co = lambda f: os.path.exists(f'{out}/{f}')          # ảnh còn trong bộ nhớ đệm của lần trước thì dùng lại
for ten, q in cfg.get('tim', {}).items():
    if co(ten + '0.jpg') and co(ten + '1.jpg') or co(f'.{ten}.da_tim') and open(f'{out}/.{ten}.da_tim').read() == q: continue     # câu tìm đã chạy xong mà ra ít hơn 2 ảnh: lần sau khỏi hỏi lại, mỗi lần hỏi Commons bận mất tới 5 phút
    try:
        d = json.loads(get('https://commons.wikimedia.org/w/api.php?' + urllib.parse.urlencode({
            'action': 'query', 'format': 'json', 'generator': 'search', 'gsrnamespace': 6, 'gsrlimit': 20, 'gsrsearch': q + ' -nude -naked -topless -nudity filetype:bitmap',
            
            'prop': 'imageinfo', 'iiprop': 'url|size|mime|extmetadata', 'iiurlwidth': 2400})))
        n = 0; time.sleep(2)
        if 'query' not in d: print('trong', ten, str(d)[:200])
        for p in sorted(d.get('query', {}).get('pages', {}).values(), key=lambda p: p['index']):
            i = p['imageinfo'][0]
            lic = i['extmetadata'].get('LicenseShortName', {}).get('value', '')
            if re.search(r'nude|naked|nudi|topless|erotic', (p['title'] + str(i['extmetadata'].get('Categories', ''))).lower()): continue     # ảnh thử phải lịch sự
            if i['mime'] != 'image/jpeg' or n >= 2 or i['width'] < (900 if ten == 'munthat' else 1800) or not lic.startswith(('CC0', 'Public', 'CC BY')): continue
            f = f'{ten}{n}.jpg'; open(f'{out}/{f}', 'wb').write(get(i.get('thumburl') or i['url'])); n += 1
            info.append([f, p['title'], i['extmetadata'].get('LicenseShortName', {}).get('value'), i['url']])
        open(f'{out}/.{ten}.da_tim', 'w').write(q)
    except Exception as e:
        print('LOI', ten, e)
for ten, u in cfg.get('link', {}).items():
    if co(ten): continue
    try: open(f'{out}/{ten}', 'wb').write(get(u)); info.append([ten, u])
    except Exception as e: print('LOI', ten, e)
if cfg.get('raw') and sum(f.startswith('raw') for f in os.listdir(out)) < cfg['raw']:
    try:
        d = json.loads(get('https://raw.pixls.us/json/getrepository.php?set=all'))
        R = d.get('data', d)
        k = 0; seen = set()
        for r in R:
            if r[0] not in ('Apple', 'Google', 'SONY', 'Sony') or 'zero/1.0' not in r[5] or r[1] in seen or k >= cfg['raw']: continue
            if r[0].upper() == 'SONY' and 'ILCE-7' not in r[1]: continue
            u = re.search(r"href='([^']+)'", r[7]).group(1).replace(' ', '%20'); seen.add(r[1])
            try: b = get(u)
            except Exception as e: print('LOI', u, e); continue
            f = f"raw{k}.{u.rsplit('.', 1)[-1].lower()}"; open(f'{out}/{f}', 'wb').write(b); info.append([f, r[0], r[1], r[2], 'CC0', u]); k += 1
    except Exception as e: print('LOI raw', e)
for i in info: print(*i, sep=' | ')
json.dump(info, open(f'{out}/nguon.json', 'w'), ensure_ascii=False)
