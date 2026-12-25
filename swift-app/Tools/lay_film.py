# Tải ảnh scan film thật (giấy phép tự do, Wikimedia Commons) làm mốc đo cho màu film. Không đưa vào app, không lưu trong kho mã.
#   lay_film.py <thư mục ra>
import json, os, re, sys, time, urllib.error, urllib.parse, urllib.request

ra = sys.argv[1]; os.makedirs(ra, exist_ok=True)
UA = {'User-Agent': 'photo-test-fetcher/1.0'}
NHOM = {
    'gold': ['Photographs taken on Kodak Gold 200 film', '2024-03-10 Kodak Gold 200', 'Photographs by Artem Svetlov/2024-03-10 Kodak Gold 200', 'Photographs by Artem Svetlov/2008-03-23 Kodak200'],
    'superia': ['Taken on Fuji Superia X-TRA 400', 'Taken on Fuji Superia 200', 'Taken on Fuji Superia X-TRA 800', 'Taken on Fuji Superia Reala'],
    'ektar': ['Photographs taken on Kodak Ektar 100 film', 'Photographs by Artem Svetlov/2021-05-01 KodakEktar100'],
    'ultramax': ['Photographs taken on Kodak UltraMax 400 film', 'Photographs by Artem Svetlov/2021-04 Kodak400'],
}

BAT_DAU = time.time(); HET = 14 * 60      # quá giờ thì dừng, giữ phần đã tải

def get(u):
    # trang nguồn nhắc tải chậm lại thì chờ một lần đúng thời gian họ bảo, còn nhắc nữa thì thôi
    for i in range(2):
        try: return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=60).read()
        except urllib.error.HTTPError as e:
            cho = int(e.headers.get('Retry-After') or 30); print('cho', e.code, cho, flush=True)
            if e.code not in (429, 503) or i or cho > 120: raise
            time.sleep(cho + 5)

nguon, hang = [], []
for ten, cs in NHOM.items():
    ok = []
    for c in cs:
        try:
            d = json.loads(get('https://commons.wikimedia.org/w/api.php?' + urllib.parse.urlencode({
                'action': 'query', 'format': 'json', 'generator': 'categorymembers', 'gcmtitle': 'Category:' + c, 'gcmtype': 'file', 'gcmlimit': 100,
                'prop': 'imageinfo', 'iiprop': 'url|size|mime|extmetadata', 'iiurlwidth': 1920})))
        except Exception as e: print('LOI', c, e, flush=True); continue
        time.sleep(5); q = []
        for p in d.get('query', {}).get('pages', {}).values():
            if 'imageinfo' not in p: continue
            i = p['imageinfo'][0]; m = i['extmetadata']; lic = m.get('LicenseShortName', {}).get('value', '')
            if re.search(r'nude|naked|nudi|topless|erotic', (p['title'] + str(m.get('Categories', ''))).lower()): continue
            if i['mime'] == 'image/jpeg' and min(i['width'], i['height']) >= 1000 and i['width'] > 1920 and lic.startswith(('CC', 'Public')):
                q.append([p['title'], i.get('thumburl') or i['url'], i['width'], i['height'], lic, re.sub('<[^>]+>', '', m.get('Artist', {}).get('value', ''))[:80]])
        ok += q[::max(1, len(q) // 5)][:5]; print(ten, c, len(q), flush=True)
    hang.append([(ten, n, o) for n, o in enumerate(ok[:9])])
# lấy xoay vòng mỗi loại film một ảnh, để hết giờ giữa chừng vẫn đủ các loại
for n in range(9):
    for h in hang:
        if n >= len(h) or time.time() - BAT_DAU > HET: continue
        ten, k, o = h[n]
        try: b = get(o[1])
        except urllib.error.HTTPError as e:
            print('LOI', o[0], e.code, flush=True)
            if e.code == 429: HET = 0
            continue
        except Exception as e: print('LOI', o[0], e, flush=True); continue
        open(f'{ra}/{ten}{k}.jpg', 'wb').write(b); nguon.append([f'{ten}{k}.jpg'] + o); time.sleep(5)
json.dump(nguon, open(f'{ra}/nguon.json', 'w'), ensure_ascii=False, indent=1); print(len(nguon), 'ảnh')
