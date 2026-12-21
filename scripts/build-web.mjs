// Chép app web Nắng Film vào www/ để Capacitor đóng gói, rồi gắn native-bridge.js.
// Dùng: node scripts/build-web.mjs [thư mục app web]
//   Mặc định lấy web-src/ nếu có, không thì ../nang-film/app (bản sao trong thư mục dự án).
//   Trên máy Windows có thể trỏ thẳng: node scripts/build-web.mjs D:\WebOCP\realestate\anh_film
import { cpSync, mkdirSync, readFileSync, rmSync, writeFileSync, existsSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const local = join(root, 'web-src');
const src = resolve(process.argv[2] || (existsSync(join(local, 'index.html')) ? local : join(root, '..', 'nang-film', 'app')));
const out = join(root, 'www');
if (!existsSync(join(src, 'index.html'))) {
  console.error('Không thấy index.html trong ' + src);
  process.exit(1);
}

rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
// sw.js chỉ dành cho bản web: trong app gốc file đã nằm sẵn trên máy, không cần service worker.
cpSync(src, out, { recursive: true, filter: p => !/[\\/]sw\.js$/.test(p) && !/[\\/](__pycache__|\.git)([\\/]|$)/.test(p) });

let html = readFileSync(join(out, 'index.html'), 'utf8');
if (!html.includes('native-bridge.js')) {
  const tag = '<script src="native-bridge.js"></script>';
  html = html.includes('</body>') ? html.replace(/<\/body>(?![\s\S]*<\/body>)/, tag + '</body>') : html + tag;
}
writeFileSync(join(out, 'index.html'), html);

await build({
  entryPoints: [join(root, 'native', 'bridge.js')],
  bundle: true,
  format: 'iife',
  target: ['safari15', 'chrome100'],
  minify: true,
  outfile: join(out, 'native-bridge.js'),
});
console.log('Đã chép app từ ' + src + ' vào www/');
