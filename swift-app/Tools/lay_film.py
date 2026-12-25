# Tải ảnh scan film thật (giấy phép tự do, Wikimedia Commons) làm mốc đo cho màu film. Không đưa vào app, không lưu trong kho mã.
#   lay_film.py <thư mục ra>
import json, os, re, sys, time, urllib.error, urllib.parse, urllib.request

ra = sys.argv[1]; os.makedirs(ra, exist_ok=True)
UA = {'User-Agent': 'photo-test-fetcher/1.0'}
NHOM = {
    'portra': ['Photographs taken on Kodak Portra 400'],
    'gold': ['Photographs taken on Kodak Gold 200 film', '2024-03-10 Kodak Gold 200', 'Photographs by Artem Svetlov/2024-03-10 Kodak Gold 200', 'Photographs by Artem Svetlov/2008-03-23 Kodak200'],
    'superia': ['Taken on Fuji Superia X-TRA 400', 'Taken on Fuji Superia 200', 'Taken on Fuji Superia X-TRA 800', 'Taken on Fuji Superia Reala'],
    'ektar': ['Photographs taken on Kodak Ektar 100 film', 'Photographs by Artem Svetlov/2021-05-01 KodakEktar100'],
    'ultramax': ['Photographs taken on Kodak UltraMax 400 film', 'Photographs by Artem Svetlov/2021-04 Kodak400'],
}

def get(u):
    for i in range(6):
        try: return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=120).read()
        except urllib.error.HTTPError as e:
            if e.code not in (429, 503) or i == 5: raise
            time.sleep(int(e.headers.get('Retry-After') or 0) + 15 * (i + 1))

nguon = []
for ten, cs in NHOM.items():
    ok = []
    for c in cs:
        d = json.loads(get('https://commons.wikimedia.org/w/api.php?' + urllib.parse.urlencode({
            'action': 'query', 'format': 'json', 'generator': 'categorymembers', 'gcmtitle': 'Category:' + c, 'gcmtype': 'file', 'gcmlimit': 100,
            'prop': 'imageinfo', 'iiprop': 'url|size|mime|extmetadata'})))
        time.sleep(3); q = []
        for p in d.get('query', {}).get('pages', {}).values():
            i = p['imageinfo'][0]; m = i['extmetadata']; lic = m.get('LicenseShortName', {}).get('value', '')
            if re.search(r'nude|naked|nudi|topless|erotic', (p['title'] + str(m.get('Categories', ''))).lower()): continue
            if i['mime'] == 'image/jpeg' and min(i['width'], i['height']) >= 1000 and i['size'] < 20e6 and lic.startswith(('CC', 'Public')):
                q.append([p['title'], i['url'], i['width'], i['height'], lic, re.sub('<[^>]+>', '', m.get('Artist', {}).get('value', ''))[:80]])
        ok += q[::max(1, len(q) // 6)][:6]; print(ten, c, len(q), flush=True)
    for n, o in enumerate(ok[:12]):
        try: b = get(o[1])
        except Exception as e: print('LOI', o[0], e); continue
        open(f'{ra}/{ten}{n}.jpg', 'wb').write(b); nguon.append([f'{ten}{n}.jpg'] + o); time.sleep(3)
json.dump(nguon, open(f'{ra}/nguon.json', 'w'), ensure_ascii=False, indent=1); print(len(nguon), 'ảnh')
