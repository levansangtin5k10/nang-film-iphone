# Tải ảnh thử về máy build. Chỉ dùng để kiểm tra màu, không đưa vào app và không lưu trong kho mã.
# anh_thu.json: {"tim": {tên: câu tìm trên Wikimedia Commons}, "link": {tên: địa chỉ}, "raw": số file RAW}
import json, os, sys, urllib.parse, urllib.request

out, cfg = sys.argv[1], json.load(open(sys.argv[2]))
os.makedirs(out, exist_ok=True)
UA = {'User-Agent': 'photo-test-fetcher/1.0'}

def get(u):
    return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=90).read()

info = []
for ten, q in cfg.get('tim', {}).items():
    try:
        d = json.loads(get('https://commons.wikimedia.org/w/api.php?' + urllib.parse.urlencode({
            'action': 'query', 'format': 'json', 'generator': 'search', 'gsrnamespace': 6, 'gsrlimit': 4, 'gsrsearch': q + ' filetype:bitmap',
            'prop': 'imageinfo', 'iiprop': 'url|size|mime|extmetadata', 'iiurlwidth': 2400})))
        n = 0
        for p in sorted(d.get('query', {}).get('pages', {}).values(), key=lambda p: p['index']):
            i = p['imageinfo'][0]
            if i['mime'] != 'image/jpeg' or n >= 2: continue
            f = f'{ten}{n}.jpg'; open(f'{out}/{f}', 'wb').write(get(i.get('thumburl') or i['url'])); n += 1
            info.append([f, p['title'], i['extmetadata'].get('LicenseShortName', {}).get('value'), i['url']])
    except Exception as e:
        print('LOI', ten, e)
for ten, u in cfg.get('link', {}).items():
    try: open(f'{out}/{ten}', 'wb').write(get(u)); info.append([ten, u])
    except Exception as e: print('LOI', ten, e)
if cfg.get('raw'):
    try:
        d = json.loads(get('https://raw.pixls.us/json/getrepository.php?set=all'))
        R = d.get('data', d)
        print('raw', len(R), str(R[0])[:700])
        open(f'{out}/raw.txt', 'w').write('\n'.join(str(r)[:500] for r in R if 'pple' in str(r) or 'ixel' in str(r)))
    except Exception as e: print('LOI raw', e)
for i in info: print(*i, sep=' | ')
json.dump(info, open(f'{out}/nguon.json', 'w'), ensure_ascii=False)
