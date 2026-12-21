// Cầu nối giữa app web Nắng Film và iOS/Android.
// Không sửa index.html: file này được gắn vào cuối trang khi build và chỉ chạy trong app gốc.
//  1. Mua Pro thật qua App Store / Google Play (RevenueCat), khôi phục giao dịch.
//  2. Lưu ảnh thẳng vào thư viện Ảnh, dự phòng bằng bảng Chia sẻ.
//  3. Rung khi bấm chụp (Haptics), thanh trạng thái, màn hình chờ.
// Chữ hiển thị viết tiếng Việt qua t(vi, en): bản tiếng Anh được đăng ký vào từ điển EN của index.html,
// nên nút EN/VI của app dịch luôn cả chữ do file này thêm vào.
import { Capacitor, registerPlugin } from '@capacitor/core';
import { Purchases, LOG_LEVEL } from '@revenuecat/purchases-capacitor';
import { Media } from '@capacitor-community/media';
import { Filesystem, Directory } from '@capacitor/filesystem';
import { Share } from '@capacitor/share';
import { StatusBar, Style } from '@capacitor/status-bar';
import { SplashScreen } from '@capacitor/splash-screen';
import { Haptics, ImpactStyle } from '@capacitor/haptics';
import { REVENUECAT_IOS_KEY, REVENUECAT_ANDROID_KEY, ENTITLEMENT, PACKAGES, PRIVACY_URL, TERMS_URL } from './config.js';

const native = Capacitor.isNativePlatform();
const platform = Capacitor.getPlatform();
const $ = id => document.getElementById(id);
// Mã của index.html nằm trong một khối { }, nên say, EN, afterPro không với tới được từ ngoài.
// index.html nên mở cho file này: window.NF = { say, EN, takeAfterPro }. Chưa có thì dùng cách dự phòng.
// setPro() là khai báo hàm nên trình duyệt vẫn đưa ra window.
const NF = () => window.NF || {};
const toast = m => {
  if (NF().say) return NF().say(m);
  const tip = $('tip'); if (tip) { tip.hidden = false; tip.textContent = m; } else console.log(m);
};
// Có từ điển EN: đăng ký bản dịch rồi trả chữ Việt, nút EN/VI của app tự dịch.
// Chưa có: chọn sẵn theo ngôn ngữ đang hiện.
const t = (vi, en) => {
  const dict = NF().EN;
  if (dict) { if (en) dict[vi.trim()] = en.trim(); return vi; } // tr() tra từ điển bằng chữ đã trim
  return en && document.documentElement.lang === 'en' ? en : vi;
};
// Chữ gốc tiếng Việt của một phần tử, kể cả khi app đang hiện tiếng Anh (trNode giữ bản gốc ở __vi).
const viText = el => [...el.childNodes].map(n => n.__vi ?? n.textContent).join('');
const applyPro = v => { try { (NF().setPro || window.setPro)(!!v); } catch (e) { console.warn('[Nắng Film] setPro', e); } };

if (native) {
  document.documentElement.classList.add('native', platform);
  StatusBar.setStyle({ style: Style.Dark }).catch(() => {});
  SplashScreen.hide().catch(() => {});
  // iOS không có navigator.vibrate: chuyển sang rung của hệ điều hành cho tiếng màn trập.
  try { navigator.vibrate = () => { Haptics.impact({ style: ImpactStyle.Light }).catch(() => {}); return true; }; } catch {}
  setupStore();
  setupSave();
  setupRaw();
}

// ---------------- Mua trong app ----------------
let ready = false, pkgs = {};

async function setupStore() {
  const apiKey = platform === 'ios' ? REVENUECAT_IOS_KEY : REVENUECAT_ANDROID_KEY;
  // Chưa có khóa RevenueCat = bản cài riêng (Sideloadly, thử nội bộ): giữ nút Mua của bản chạy thử,
  // bấm là mở Pro ngay trên máy. Bản nộp lên store BẮT BUỘC phải điền khóa trong native/config.js.
  if (!apiKey) { console.warn('[Nắng Film] Chưa có khóa RevenueCat: Pro mở thử trên máy'); return; }
  try {
    await Purchases.setLogLevel({ level: LOG_LEVEL.WARN });
    await Purchases.configure({ apiKey });
    ready = true;
    await Purchases.addCustomerInfoUpdateListener(info => applyPro(hasPro(info)));
    const { customerInfo } = await Purchases.getCustomerInfo();
    applyPro(hasPro(customerInfo));
    await loadPrices();
  } catch (e) { console.warn('[Nắng Film] RevenueCat', e); }
  wirePaywall();
}

const hasPro = info => !!info?.entitlements?.active?.[ENTITLEMENT];

async function loadPrices() {
  const off = await Purchases.getOfferings();
  const list = off?.current?.availablePackages || [];
  for (const [plan, id] of Object.entries(PACKAGES)) {
    const p = list.find(x => x.identifier === id);
    if (p) pkgs[plan] = p;
  }
  // Hiện giá thật của cửa hàng (theo tiền tệ của từng người), Apple bắt buộc giá hiển thị phải khớp.
  document.querySelectorAll('#pw [data-plan]').forEach(b => {
    const p = pkgs[b.dataset.plan];
    if (!p) return;
    const pr = p.product, price = b.querySelector(':scope > span:last-child'), small = b.querySelector('small');
    if (b.dataset.plan === 'y') {
      if (price && pr.pricePerMonthString) price.textContent = t(pr.pricePerMonthString + '/th', pr.pricePerMonthString + '/mo');
      const free = pr.introPrice && pr.introPrice.price === 0, [vi, en] = trialText(pr.introPrice || {});
      if (small) small.textContent = free ? t(`Dùng thử ${vi}, sau đó ${pr.priceString}/năm`, `${en} free trial, then ${pr.priceString}/year`) : t(pr.priceString + '/năm', pr.priceString + '/year');
    } else if (price) price.textContent = pr.priceString;
  });
  updateBuyLabel();
}

function trialText(ip) {
  const n = ip.periodNumberOfUnits || 1, u = String(ip.periodUnit || 'DAY').toUpperCase();
  const vi = { DAY: 'ngày', WEEK: 'tuần', MONTH: 'tháng', YEAR: 'năm' }[u] || 'ngày', en = { DAY: 'day', WEEK: 'week', MONTH: 'month', YEAR: 'year' }[u] || 'day';
  return [n + ' ' + vi, n + '-' + en];
}

const selPlan = () => document.querySelector('#pw [data-plan][aria-pressed="true"]')?.dataset.plan || 'y';

function updateBuyLabel() {
  const b = $('buy'), p = pkgs[selPlan()];
  if (!b || !p) return;
  const pr = p.product;
  b.textContent = selPlan() === 'y' && pr.introPrice?.price === 0 ? t('Dùng thử miễn phí', 'Start free trial') : t('Mua ' + pr.priceString, 'Buy ' + pr.priceString);
}

function wirePaywall() {
  const pw = $('pw'), buy = $('buy'), rst = $('rst'), note = $('pwn');
  if (!pw || !buy) return;
  // Thay chữ "Bản chạy thử" bằng điều khoản gia hạn tự động và link chính sách (Apple 3.1.2, Google Play).
  if (note) {
    const store = platform === 'ios' ? 'Apple ID' : 'Google Play';
    const link = (href, vi, en) => { const a = document.createElement('a'); a.href = href; a.target = '_blank'; a.rel = 'noopener'; a.style.color = 'inherit'; a.textContent = t(vi, en); return a; };
    note.replaceChildren(
      t(`Gói năm tự gia hạn, tiền trừ vào tài khoản ${store} khi hết thời gian dùng thử. Hủy bất cứ lúc nào trong phần Đăng ký của ${store}, chậm nhất 24 giờ trước kỳ gia hạn.`,
        `The yearly plan renews automatically and is charged to your ${store} account when the trial ends. Cancel anytime in your ${store} subscriptions at least 24 hours before renewal.`), ' ',
      link(TERMS_URL, 'Điều khoản', 'Terms'), ' · ', link(PRIVACY_URL, 'Quyền riêng tư', 'Privacy'));
  }
  pw.addEventListener('click', e => { if (e.target.closest('[data-plan]')) setTimeout(updateBuyLabel, 0); });
  // Ghi đè nút Mua của bản chạy thử (bản web chỉ bật Pro trên máy).
  buy.onclick = async () => {
    if (!ready) return toast(t('Chưa kết nối được cửa hàng. Kiểm tra mạng rồi thử lại.', "Can't reach the store. Check your connection and try again."));
    let p = pkgs[selPlan()];
    if (!p) { try { await loadPrices(); } catch {} p = pkgs[selPlan()]; }
    if (!p) return toast(t('Gói này chưa có trên cửa hàng.', "This plan isn't available in the store yet."));
    buy.disabled = true;
    try {
      const { customerInfo } = await Purchases.purchasePackage({ aPackage: p });
      if (hasPro(customerInfo)) { applyPro(true); done(t('Cảm ơn bạn! Đã mở Nắng Film Pro', 'Thank you! Nắng Film Pro is unlocked')); }
    } catch (e) {
      if (!e?.userCancelled && e?.code !== '1') toast(t('Chưa mua được: ' + (e?.message || 'lỗi cửa hàng'), 'Purchase failed: ' + (e?.message || 'store error')));
    } finally { buy.disabled = false; }
  };
  if (rst) rst.onclick = async () => {
    if (!ready) return toast(t('Chưa kết nối được cửa hàng.', "Can't reach the store."));
    rst.disabled = true;
    try {
      const { customerInfo } = await Purchases.restorePurchases();
      if (hasPro(customerInfo)) { applyPro(true); done(t('Đã khôi phục Nắng Film Pro', 'Nắng Film Pro restored')); }
      else toast(t('Không tìm thấy giao dịch Pro nào của tài khoản này.', 'No Pro purchase found for this account.'));
    } catch (e) { toast(t('Chưa khôi phục được: ' + (e?.message || 'lỗi cửa hàng'), 'Restore failed: ' + (e?.message || 'store error'))); }
    finally { rst.disabled = false; }
  };
}

function done(msg) {
  $('pw')?.close();
  toast(msg);
  // Làm tiếp việc đang dở trước khi màn hình Pro hiện ra (ví dụ: lưu ảnh với máy Pro).
  const f = NF().takeAfterPro?.();
  if (typeof f === 'function') setTimeout(f, 60);
}

// ---------------- Lưu ảnh ----------------
// Hai nút lưu: #dl trong hộp kết quả (ảnh #res) và #rsh trong Cuộn film (ảnh #ri).
const SAVED_ROLL = t('Bấm Lưu vào Ảnh. Ảnh cũng được cất vào Cuộn film.', "Tap Save to Photos. It's also kept in your Film roll.");
const SAVED_LOCAL = t('Bấm Lưu vào Ảnh. Ảnh chỉ nằm trên máy của bạn.', 'Tap Save to Photos. Your photo stays on your device.');

function setupSave() {
  wireSave('dl', 'res', 'msg', t('Lưu vào Ảnh', 'Save to Photos'));
  wireSave('rsh', 'ri', 'rm', t('Lưu vào Ảnh', 'Save to Photos'));
  // Chữ hướng dẫn của bản web nói "nhấn giữ vào ảnh", sửa lại cho app gốc.
  const fix = () => {
    const m = $('msg');
    const mv = m && viText(m);
    if (mv && /Nhấn giữ|Bấm Lưu vào máy/.test(mv)) m.textContent = /Cuộn film/.test(mv) ? SAVED_ROLL : SAVED_LOCAL;
    const r = $('rm');
    if (r && /Nhấn giữ/.test(viText(r))) r.textContent = t('Bấm Lưu vào Ảnh để lưu vào thư viện Ảnh.', 'Tap Save to Photos to add it to your library.');
  };
  fix();
  new MutationObserver(fix).observe(document.body, { subtree: true, childList: true, characterData: true });
}

function wireSave(btnId, imgId, msgId, label) {
  // Hộp thoại che mất say(), nên báo kết quả ngay trong hộp thoại.
  const tell = t => { const m = $(msgId); if (m) m.textContent = t; else toast(t); };
  const btn = $(btnId);
  if (!btn) return;
  btn.hidden = false;
  btn.textContent = label;
  btn.onclick = async e => {
    e?.stopImmediatePropagation?.();
    const data = await imageDataUrl($(imgId)?.src);
    if (!data) return tell(t('Chưa có ảnh để lưu.', 'No photo to save yet.'));
    btn.disabled = true;
    try {
      const opts = { path: data };
      if (platform === 'android') { opts.albumIdentifier = await androidAlbum(); opts.fileName = 'NangFilm_' + Date.now(); }
      await Media.savePhoto(opts);
      tell(t('Đã lưu vào thư viện Ảnh.', 'Saved to Photos.'));
    } catch (err) {
      console.warn('[Nắng Film] savePhoto', err);
      await shareFallback(data);
    } finally { btn.disabled = false; }
  };
}

async function imageDataUrl(src) {
  if (!src) return null;
  if (src.startsWith('data:')) return src;
  const blob = await (await fetch(src)).blob();
  return new Promise(r => { const f = new FileReader(); f.onload = () => r(f.result); f.onerror = () => r(null); f.readAsDataURL(blob); });
}

let albumId = null;
async function androidAlbum() {
  if (albumId) return albumId;
  const name = 'Nắng Film';
  const find = async () => (await Media.getAlbums()).albums.find(a => a.name === name)?.identifier;
  albumId = await find();
  if (!albumId) { await Media.createAlbum({ name }); albumId = await find(); }
  return albumId;
}

async function shareFallback(data) {
  try {
    const name = 'NangFilm_' + Date.now() + '.jpg';
    const { uri } = await Filesystem.writeFile({ path: name, data: data.split(',')[1], directory: Directory.Cache });
    await Share.share({ title: 'Nắng Film', files: [uri] });
  } catch (e) { if (!/cancel/i.test(e?.message || '')) toast(t('Chưa lưu được ảnh.', "Couldn't save the photo.")); }
}

// ---------------- Ảnh RAW (iOS: plugin NangRaw trong app, giải mã bằng Core Image) ----------------
// index.html gọi Capacitor.Plugins.NangRaw.decode({ data, name, maxSide }) -> { path, width, height }.
// Thêm: window.NFNative.pickRaw({ maxSide }) mở thư viện Ảnh lấy đúng file gốc (RAW không bị iOS đổi sang JPEG),
// trả về { file, width, height, raw } (file là File JPEG đã rửa, hoặc ảnh gốc nếu không phải RAW), hoặc null khi bấm Hủy.
function setupRaw() {
  if (platform !== 'ios') return;
  const NangRaw = registerPlugin('NangRaw');
  try { window.Capacitor.Plugins.NangRaw = window.Capacitor.Plugins.NangRaw || NangRaw; } catch {}
  const pickRaw = async (opts = {}) => {
    const r = await NangRaw.pick({ maxSide: opts.maxSide || 0 });
    if (!r || r.cancelled || !r.path) return null;
    const blob = await (await fetch(Capacitor.convertFileSrc(r.path))).blob();
    const name = r.raw ? (r.name || 'raw').replace(/\.[^.]+$/, '') + '.jpg' : (r.name || 'anh.jpg');
    const file = new File([blob], name, { type: r.raw ? 'image/jpeg' : (blob.type || 'image/jpeg'), lastModified: Date.now() });
    return { file, width: r.width, height: r.height, raw: !!r.raw };
  };
  window.NFNative = Object.assign(window.NFNative || {}, { raw: true, pickRaw });
}
