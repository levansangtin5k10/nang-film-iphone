// Lõi màu của Nắng Film trên GPU. Công thức màu lấy từ bản web (index.html), chạy ở 16 bit
// thay cho 8 bit, thêm quầng sáng nhiều tầng, khoảng sáng dư của RAW và làm nét có chặn viền.
#include <metal_stdlib>
using namespace metal;

constant float3 L = float3(.2126, .7152, .0722);
constexpr sampler lin(coord::normalized, address::clamp_to_edge, filter::linear);
constexpr sampler linMip(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear, max_anisotropy(4));

struct VOut { float4 pos [[position]]; float2 uv; };

vertex VOut fullVS(uint id [[vertex_id]]) {
    float2 q = float2(id == 1 ? 3. : -1., id == 2 ? 3. : -1.);
    VOut o; o.pos = float4(q, 0., 1.); o.uv = float2(q.x * .5 + .5, .5 - q.y * .5);
    return o;
}

// ---- Cắt, xoay, nghiêng: ảnh gốc -> ảnh nền ----
struct GeoU { float a, b, c, d, tx, ty; };   // uv ảnh nền -> uv ảnh gốc

static float2 aff(float2 p, float a, float b, float c, float d, float tx, float ty) {
    return float2(a * p.x + c * p.y + tx, b * p.x + d * p.y + ty);
}

/// Nội suy Catmull-Rom: ảnh thu nhỏ, xoay hay phóng đều căng nét hơn nội suy thẳng.
static float3 crisp(texture2d<float> t, float2 uv, float lod) {
    uint n = uint(lod); float2 z = float2(t.get_width(n), t.get_height(n)), x = uv * z, c = floor(x - .5) + .5, f = x - c;
    float2 w0 = f * (-.5 + f * (1. - .5 * f)), w1 = 1. + f * f * (-2.5 + 1.5 * f), w2 = f * (.5 + f * (2. - 1.5 * f)), w3 = f * f * (-.5 + .5 * f), w12 = w1 + w2;
    float2 a = (c - 1.) / z, b = (c + w2 / w12) / z, d = (c + 2.) / z; constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::nearest);
#define T(X, Y) t.sample(s, float2(X, Y), level(lod)).rgb
    float3 o = T(b.x, b.y) * w12.x * w12.y + (T(a.x, b.y) * w0.x + T(d.x, b.y) * w3.x) * w12.y + (T(b.x, a.y) * w0.y + T(b.x, d.y) * w3.y) * w12.x
             + (T(a.x, a.y) * w0.x + T(d.x, a.y) * w3.x) * w0.y + (T(a.x, d.y) * w0.x + T(d.x, d.y) * w3.x) * w3.y;
#undef T
    return max(o, 0.);
}

fragment float4 geoFS(VOut in [[stage_in]], constant GeoU &g [[buffer(0)]], texture2d<float> src [[texture(0)]]) {
    float2 p = aff(in.uv, g.a, g.b, g.c, g.d, g.tx, g.ty);
    float l = max(0., src.calculate_unclamped_lod(linMip, p) - .25), top = float(src.get_num_mip_levels() - 1); l = min(l, top);
    float n = floor(l), f = l - n; float3 o = crisp(src, p, n);
    if (f > .01 && n < top) o = mix(o, crisp(src, p, n + 1.), f);
    return float4(o, 1.);
}

// ---- Nền sáng cục bộ (lưới song phương), tính một lần cho mỗi khung ảnh ----
struct GridU { float mn, h; };

kernel void gridCS(texture2d<float, access::sample> thumb [[texture(0)]],
                   texture2d<float, access::write> out [[texture(1)]],
                   constant GridU &g [[buffer(0)]],
                   uint2 id [[thread_position_in_grid]]) {
    uint W = thumb.get_width(), H = thumb.get_height();
    if (id.x >= W || id.y >= H * 9) return;
    uint k = id.y / H;
    float2 c = float2(float(id.x) + .5, float(id.y % H) + .5), px = 1. / float2(W, H);
    float R0 = g.mn * .09 * float(H) / g.h;
    if (k == 8) { out.write(float4(0.), id); return; }
    float l0 = float(k) / 7., bs = l0 * .6, bw = .6;
    for (int i = 0; i < 40; i++) {
        float f = float(i) + .5;
        float le = min(1., dot(thumb.sample(lin, (c + float2(cos(f * 2.39996), sin(f * 2.39996)) * sqrt(f / 40.) * R0) * px).rgb, L));
        float w = exp(-(le - l0) * (le - l0) * 16.);
        bs += le * w; bw += w;
    }
    out.write(float4(min(1., bs / bw)), id);
}

// ---- Quầng sáng: tách vùng chói rồi làm nhoè hai cỡ ----
fragment float4 brightFS(VOut in [[stage_in]], texture2d<float> base [[texture(0)]]) {
    float3 c = min(base.sample(lin, in.uv).rgb, float3(1.6));
    float le = dot(c, L), h = max(0., le - .74) * 3.;
    // đèn màu bão hoà vẫn phải toả sáng dù độ chói thấp
    float m = max(c.r, max(c.g, c.b));
    // lưng film chỉ hắt lại ánh đỏ và vàng; ánh xanh bị lớp lọc vàng chặn nên không sinh quầng
    h = max(h, max(0., m - .93) * 5. * smoothstep(.12, .5, m - min(c.r, min(c.g, c.b))) * smoothstep(.12, .55, c.r * .7 + c.g * .45));
    return float4(c / max(m, 1e-3) * h, h);
}

struct BlurU { float dx, dy, sigma, pad; };

fragment float4 blurFS(VOut in [[stage_in]], constant BlurU &b [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
    int r = int(ceil(b.sigma * 2.6));
    float2 px = float2(b.dx, b.dy) / float2(t.get_width(), t.get_height());
    float4 s = t.sample(lin, in.uv); float w = 1.;
    for (int i = 1; i <= r; i += 2) {
        float g0 = exp(-float(i * i) / (2. * b.sigma * b.sigma)), g1 = exp(-float((i + 1) * (i + 1)) / (2. * b.sigma * b.sigma));
        float g = g0 + g1, o = float(i) + g1 / g;
        s += (t.sample(lin, in.uv + px * o) + t.sample(lin, in.uv - px * o)) * g;
        w += 2. * g;
    }
    return s / w;
}

// ---- Công thức chính ----
struct ColorU {
    float zx, zy, a, b, c, d, tx, ty;                    // kích thước, phép đổi uv nền -> uv gốc
    float amt, smooth_, bright, rosy, even, ex, con, hi;
    float sh, wh, bk, warm, tint, sat, dh, nr;
    float grain, gz, vig, hal, leak, depth, pop, shp;
    float skp, ana, heal, fr, fe, pr, fd, bm;
    float rr, rcx, rcy, rex, rwm, rsat, rinv, headroom;
    float hasMask, hasFace, flash, leakN, hasDust, hasProt, seed, outScale;
    float lk[24];                                         // 3 vệt sáng: cx, cy, r, a, màu rgb, trống
    float hx, hy, hw, hh, cool, lop, near0, haze, mem, x1, x2, x3;         // chỗ của lớp xóa mụn trên ảnh gốc; cool: gỡ ám tím của màu Lam Chiều
};

static float skin(float3 q) {
    float v = dot(q, float3(.299, .587, .114)), x = ((q.r - v) * .713 - .1) / .1, w = ((q.b - v) * .564 + .08) / .1;
    return clamp(1.8 - x * x - w * w, 0., 1.) * clamp((v - .12) / .15, 0., 1.);
}
static float rnd(float2 q) {
    q = fract(q * float2(.1031, .1030)); q += dot(q, q.yx + 33.33);
    return fract((q.x + q.y) * q.x * 7.13 + q.y);
}
static float vn(float2 q) {
    float2 i = floor(q), f = fract(q); f = f * f * (3. - 2. * f);
    return mix(mix(rnd(i), rnd(i + float2(1., 0.)), f.x), mix(rnd(i + float2(0., 1.)), rnd(i + float2(1., 1.)), f.x), f.y);
}
// mỗi cỡ hạt xoay một góc khác nhau, nếu không ảnh phóng 100% sẽ lộ vân ô vuông như vải
static float2 xoay(float2 q, float a) { float c = cos(a), s = sin(a); return float2(q.x * c - q.y * s, q.x * s + q.y * c); }
static float hat(float2 q) { return (vn(xoay(q, .46) * .95) + vn(xoay(q, 1.07) * .52 + 31.) * .8) / 1.8 - .5; }
static float3 film(texture3d<float> lut, float3 q) {
    return lut.sample(lin, (clamp(q, 0., 1.) * 32. + .5) / 33.).rgb;
}
static float3 screen3(float3 b, float3 s) { return 1. - (1. - b) * (1. - s); }
static float2 gold(float f, float k) { return float2(cos(f * 2.39996 + k), sin(f * 2.39996 + k)); }

fragment float4 colorFS(VOut in [[stage_in]], constant ColorU &u [[buffer(0)]],
                        texture2d<float> t [[texture(0)]], texture3d<float> lut [[texture(1)]],
                        texture2d<float> bg [[texture(2)]], texture2d<float> gT [[texture(3)]],
                        texture2d<float> gW [[texture(4)]], texture2d<float> mask [[texture(5)]],
                        texture2d<float> face [[texture(6)]], texture2d<float> dust [[texture(7)]],
                        texture2d<float> prot [[texture(8)]], texture2d<float> healT [[texture(9)]],
                        texture2d<float> xa [[texture(10)]], texture2d<float> own [[texture(11)]]) {
    float2 z = float2(u.zx, u.zy), p0 = in.uv, p = p0;
    float mn = min(z.x, z.y), fm = 1., amt = u.amt, full = u.x2 > 0. ? u.x2 : mn;     // full: cạnh ngắn lúc đủ nét, để hạt và độ nét không đổi khi kéo tay ở cỡ nhỏ hơn
    if (u.fe > 0.) {
        float2 c = (p0 - .5) * z / mn * 2.; float r = length(c);
        p = .5 + (p0 - .5) * (1. - u.fe * .42 + u.fe * .21 * r * r);
        fm = 1. - u.fe * smoothstep(1.05, 1.35, r);
    }
    float3 o = max(t.sample(lin, p).rgb, 0.);
    if (u.pr > 0.) {
        float3 g1 = t.sample(lin, p + float2(.07, .01) * u.pr).rgb, g2 = t.sample(lin, p - float2(.02, .06) * u.pr).rgb;
        o = 1. - (1. - min(o, 1.)) * (1. - min(g1, 1.) * float3(.45, .3, .38) * u.pr) * (1. - min(g2, 1.) * float3(.3, .4, .45) * u.pr);
    }
    if (u.fr > 0.) {
        float2 dd = (p - .5) * u.fr * .009 * min(1., dot(p - .5, p - .5) * 4.);
        // ống nhựa thật: màu đỏ và lam loang dần ra mép, không thành hai bóng tách cứng (Sang chụp bản 433: viền đỏ xanh rời quanh người)
        o.r = (t.sample(lin, p + dd * .35).r + t.sample(lin, p + dd).r + t.sample(lin, p + dd * 1.65).r) / 3.;
        o.b = (t.sample(lin, p - dd * .35).b + t.sample(lin, p - dd).b + t.sample(lin, p - dd * 1.65).b) / 3.;
    }
    // ống kính cũ: chi tiết nhỏ nhất mềm đi, ra góc gần như nhau (đo 94 ảnh film: góc không mềm hơn giữa). Làm trên ảnh gốc, trước màu và hạt, nên hạt vẫn rõ mà cảnh không gắt như máy số
    if (u.mem > 0.) {
        float2 e = (p0 - .5) * z / length(z) * 2.; float far = 1. + .1 * dot(e, e); float3 s = o * 1.6; float w = 1.6;
        for (int i = 0; i < 8; i++) { float f = float(i) * .7854, g = i % 2 ? .55 : 1.; s += t.sample(lin, p + float2(cos(f), sin(f)) * mn * (i % 2 ? .0023 : .0014) * far / z).rgb * g; w += g; }
        o = mix(o, s / w, min(1., u.mem));
        // điện thoại tự làm nổi khối từng mép lá, viên đá, gợn mây. Đo 100 ảnh film: tương phản mảng nhỏ và vừa ở app cao hơn 15 tới 20 phần trăm, mảng to thì bằng. Hạ đúng hai cỡ đó, màu giữ nguyên; ảnh có người thì nhẹ tay
        // góc xoay đổi theo điểm ảnh để vật mảnh như cột, dây không in bóng lặp ra xung quanh
        float ro = 6.2832 * fract(52.9829189 * fract(dot(floor(p0 * z / mn * 1400.), float2(.06711056, .00583715)))), near = 0.;
        for (int i = 0; i < 24; i++) { float f = float(i); near += dot(t.sample(lin, p + gold(f, ro) * ((f + .5) / 24.) * mn * .08 / z).rgb, L); }
        near /= 24.; float nd = 2. * (dot(o, L) - near) / (dot(o, L) + near + .04);
        o *= max(0., 1. - (u.x1 > 0. ? .2 : .65) * smoothstep(0., .08, u.mem) * nd / (1. + .8 * abs(nd)));
    }
    // ống nhựa máy dùng một lần (u.x3): cả mảng nhỏ mềm đi, không chỉ chi tiết li ti như mem. Bán kính .0035 đến .0065 cạnh ngắn, mạnh dần ra góc và ra cảnh xa;
    // chủ thể gần giữa ảnh chỉ mềm nhẹ nên vẫn đọc được. Đoán mù vòng 40, 41: ảnh máy Dùng 1 Lần bị bắt vì nét sâu đều như điện thoại
    if (u.x3 > 0.) {
        float2 e = (p0 - .5) * z / length(z) * 2.; float c = min(1., dot(e, e));
        float far = u.near0 > 0. ? smoothstep(.1, .7, (u.near0 - xa.sample(lin, aff(p, u.a, u.b, u.c, u.d, u.tx, u.ty)).r) / max(u.near0, .15)) : .35, q = max(c, far);
        float r = mn * (.0035 + .003 * q); float3 s = o;
        for (int i = 0; i < 12; i++) { float f = float(i) + .5; s += t.sample(lin, p + gold(f, .9) * sqrt(f / 12.) * r / z).rgb; }
        o = mix(o, s / 13., min(1., u.x3 * (.45 + .55 * q)));
    }
    // giảm nhiễu: độ sáng nhẹ tay, nhiễu màu mạnh tay ở vùng tối
    if (u.nr > 0.) {
        float y = dot(o, L), aw = 1., ay = y; float3 ac = o - y;
        for (int i = 0; i < 12; i++) {
            float f = float(i) + .5; float3 c = t.sample(lin, p + gold(f, 0.) * sqrt(f / 12.) * mn * .006 / z).rgb;
            float ye = dot(c, L), w = exp(-(ye - y) * (ye - y) * 300.); ac += (c - ye) * w; ay += ye * w; aw += w;
        }
        float sd = 1. - smoothstep(.08, .6, y); float3 ac2 = o - y; float aw2 = 1.;
        for (int i = 0; i < 16; i++) {
            float f = float(i) + .5; float3 c = t.sample(lin, p + gold(f, 1.) * sqrt(f / 16.) * mn * .02 / z).rgb;
            float ye = dot(c, L), w = exp(-(ye - y) * (ye - y) * 900.); ac2 += (c - ye) * w; aw2 += w;
        }
        float3 cc2 = mix(ac / aw, ac2 / aw2, smoothstep(.2, .8, sd));
        o = mix(y, ay / aw, u.nr * .65 * sd) + mix(o - y, cc2, min(1., u.nr * (.9 + 1.2 * sd))) * (1. - .36 * u.nr * (1. - smoothstep(.03, .22, y)));
    }
    float2 sp = aff(p, u.a, u.b, u.c, u.d, u.tx, u.ty);
    float av = 0., pg = 1.; float3 fix = 0.;
    if (u.heal > 0.) { float2 e = (sp - float2(u.hx, u.hy)) / float2(u.hw, u.hh); if (all(e > 0.) && all(e < 1.)) { fix = healT.sample(lin, e).rgb * u.heal; o = max(o + fix, 0.); } }
    if (u.hasMask > .5) {
        pg = mix(.2, 1., smoothstep(.15, .55, mask.sample(lin, sp).r));
        if (u.pop > 0.) {
            for (int i = 0; i < 16; i++) {
                float f = float(i) + .5; float2 e = p + gold(f, 0.) * sqrt(f / 16.) * mn * .05 / z;
                av += mask.sample(lin, aff(e, u.a, u.b, u.c, u.d, u.tx, u.ty)).r;
            }
            av = (av + mask.sample(lin, sp).r) / 17.;
        }
    }
    float3 q = o; float k = skin(o) * pg;
    // chi tiết nhỏ (thớ vải, lỗ chân lông), chỉ lấy độ sáng; hai cỡ để ảnh lớn vẫn căng nét
    float2 p1 = mn / full / z, px = max(full * .0011, 1.) * p1;
    float lo = dot(o - fix, L);
    float n1 = dot(t.sample(lin, p + float2(px.x, 0.)).rgb, L), n2 = dot(t.sample(lin, p - float2(px.x, 0.)).rgb, L),
          n3 = dot(t.sample(lin, p + float2(0., px.y)).rgb, L), n4 = dot(t.sample(lin, p - float2(0., px.y)).rgb, L);
    float hf = lo - (n1 + n2 + n3 + n4) * .25, hs = hf, fine = 0.;
    {
        float m1 = dot(t.sample(lin, p + p1).rgb, L), m2 = dot(t.sample(lin, p - p1).rgb, L),
              m3 = dot(t.sample(lin, p + float2(p1.x, -p1.y)).rgb, L), m4 = dot(t.sample(lin, p + float2(-p1.x, p1.y)).rgb, L);
        fine = lo - (m1 + m2 + m3 + m4) * .25;
        hs = hf * .65 + fine * .75;
        // chặn viền trắng quanh mép tương phản mạnh, bỏ qua nhiễu li ti ở vùng tối
        float hiL = max(max(n1, n2), max(n3, n4)), loL = min(min(n1, n2), min(n3, n4)), e = .01 + (hiL - loL) * .11;
        hs = clamp(hs, -e, e) * smoothstep(.002, .012 + .014 * (1. - smoothstep(.05, .3, lo)), abs(hs));
    }
    float fp = 0., fq = 0., fg = .5;
    if (u.hasFace > .5) { float4 sf = face.sample(lin, sp); fg = sf.g; fp = sf.b; fq = 1. - sf.a; }
    if (u.smooth_ > 0.) {
        float3 s = o, va = o; float w = 1., na = 1.;
        for (int i = 1; i < 33; i++) {
            float f = float(i), r = sqrt(f / 32.) * mn * .014;
            float3 e = t.sample(lin, p + gold(f, 0.) * r / z).rgb, d = e - o;
            float dl = dot(d, L); float3 dk = d - dl;
            float v = exp(-dl * dl * (dl > 0. ? 34. : 70.) - dot(dk, dk) * 240.);
            s += e * v; w += v; va += e; na += 1.;
        }
        s /= w; va /= na;
        float sm = min(1., k * u.smooth_ * (u.hasFace > .5 ? mix(.6, 1.15, fp) * (1. - .88 * fq) : 1.));
        q = mix(o, s, sm * .9) + clamp(hf, -.022, .022) * sm * mix(.45, .34, u.smooth_);
        float ly = dot(q, L), la0 = dot(va, L);
        q *= mix(1., min(1., (la0 * 1.06 + .03) / max(ly, 1e-3)), sm * .7 * smoothstep(.6, .88, ly));
    }
    q = max(q, 0.);
    if (u.lop > 0.) {      // chủ thể sáng nhất, cảnh xa lùi vào tối và nhạt màu dần, vật sát máy cũng trầm xuống: mắt thấy ảnh có nhiều lớp
        float d = xa.sample(lin, sp).r, me = own.sample(lin, sp).r, y = dot(min(q, 1.), L);
        // tóc xoăn, mép áo: màu tường cũ còn lẫn trong viền chủ thể, phải nhạt theo phông, không thì thành một đường viền vàng
        float in8 = 0., low = d; { float2 sz = float2(own.get_width(), own.get_height()); float r = .016 * min(sz.x, sz.y); for (int i = 0; i < 8; i++) { float t = float(i) * .7854; float2 g = float2(cos(t), sin(t)) * r / sz; in8 += own.sample(lin, sp + g).r / 8.; low = min(low, xa.sample(lin, sp + g * 1.8).r); } }
        float away = smoothstep(.15, .8, (u.near0 - d) / max(u.near0, .15)), rim = me * (1. - smoothstep(.6, 1., in8)) * smoothstep(.15, .8, (u.near0 - low) / max(u.near0, .15));
        rim *= 1. - smoothstep(.35, .55, max(q.r, max(q.g, q.b)) - min(q.r, min(q.g, q.b)));      // cánh hoa, áo màu đậm giữ nguyên màu tới tận mép, chỉ màu tường nhạt lẫn trong tóc mới phai
        float far = away * (1. - me), fore = smoothstep(.25, .6, d - u.near0) * (1. - me);
        float ev = 1.2 * (.13 * (1. - far) * (1. - fore) - .42 * (far + .4 * rim) * (1. - smoothstep(.55, .95, y)) - .2 * fore);
        float3 l = pow(q, float3(2.2)) * exp2(u.lop * ev); l = mix(l, float3(dot(l, L)), u.lop * .14 * (far + 1.4 * rim));
        q = pow(max(mix(l, float3(.42, .5, .6), u.lop * .045 * u.haze * far), 0.), float3(1. / 2.2));
    }
    q = mix(q, pow(q, float3(1. / (1. + .45 * u.bright))), k);
    q = mix(q, q * float3(1. + .05 * u.rosy, 1. - .025 * u.rosy, 1. + .015 * u.rosy), k);
    if (u.even > 0.) {
        float yy = dot(q, L); float3 ch = q - yy, id = normalize(float3(.62, -.1, -.78));
        float cl0 = length(ch), al = max(0., dot(ch, id)); float3 tg = id * mix(al, .075 + yy * .05, .55);
        q = mix(q, yy + mix(ch, tg, .8), u.even * k * smoothstep(0., .04, cl0));
    }
    // nền sáng cục bộ
    float l0 = dot(q, L), ba; {
        float gw = float(bg.get_width()), gh = float(bg.get_height()) / 9.;
        float2 pc = float2(clamp(p.x, .5 / gw, 1. - .5 / gw), clamp(p.y, .5 / gh, 1. - .5 / gh));
        float lk = clamp(l0, 0., 1.) * 7., k0 = min(floor(lk), 6.);
        ba = mix(bg.sample(lin, float2(pc.x, (k0 + pc.y) / 9.)).r, bg.sample(lin, float2(pc.x, (k0 + 1. + pc.y) / 9.)).r, lk - k0);
    }
    float4 g1 = gT.sample(lin, p), g2 = gW.sample(lin, p);
    float3 l = pow(max(q, 0.), float3(2.2)); float y0 = dot(l, L);
    if (u.headroom < 1.01) {   // vùng cháy của ảnh thường: kéo về trung tính. RAW còn dư sáng thì giữ màu thật.
        float mo = max(min(o.r, o.g), min(max(o.r, o.g), o.b)), cl = smoothstep(.9, .995, mo) * mix(.15, 1., smoothstep(.6, .9, min(o.r, min(o.g, o.b))));     // hoa vàng rực có hai kênh gần kịch trần nhưng chưa cháy
        if (cl > 0.) { float ml = max(l.r, max(l.g, l.b)); l = mix(l, float3(mix(dot(l, L), ml, .65)), cl * .55); y0 = dot(l, L); }
    }
    l *= exp2(float3(.42 * u.warm + .1 * u.tint, -.24 * u.tint, -.5 * u.warm + .1 * u.tint));
    l *= mix(1., y0 / max(dot(l, L), 1e-5), .85);
    float E = u.ex * 1.65 + u.pop * mix(-.75, .4, smoothstep(.1, .9, av)), B = clamp(ba * exp2(E / 2.2), 0., 1.4);
    l *= exp2(E + u.sh * 1.7 * (1. - smoothstep(.05, .6, B)) * smoothstep(0., .07, B + .015) * (1. - .85 * smoothstep(.45, .9, max(q.r, max(q.g, q.b))))
              + u.hi * 1.5 * smoothstep(.4, .85, B) * (1. - (u.headroom > 1.01 ? 0. : .75) * smoothstep(.86, 1., B)));
    if (u.hasFace > .5) l *= exp2((fg - .5) * 4. * mix(.6, 1., k));
    float rw = 0.;
    if (u.rr > 0.) {
        rw = 1. - smoothstep(u.rr * .45, u.rr, length((p - float2(u.rcx, u.rcy)) * z) / mn);
        if (u.rinv > .5) rw = 1. - rw;
        l *= exp2(float3(u.rex * 1.6 + .42 * u.rwm, u.rex * 1.6, u.rex * 1.6 - .5 * u.rwm) * rw);
    }
    // vai film: vùng sáng cong dần về trắng, không cháy cụt
    {
        float S0 = amt > 0. ? .62 : .97, W = max(S0 + .45, exp2(E + u.hi * 1.5 * (u.hi < 0. ? .25 : 1.)) * u.headroom), m = max(l.r, max(l.g, l.b));
        if (m > S0) {
            float a = (W - S0) / (1. - S0) - 1., t0 = min(1., (m - S0) / (W - S0)), nm = S0 + (1. - S0) * t0 * (1. + a) / (1. + a * t0);
            float d1 = max(0., m - .8);      // ngả trắng từ từ, đèn xanh dương đậm vẫn giữ màu
            // vàng rực thuần (hoa hướng dương, áo dài vàng): chỉ cần pha chút trắng là kênh xanh vọt lên, hoa thành màu kem
            float lo = min(l.r, min(l.g, l.b)) / m, md = (l.r + l.g + l.b) / m - 1. - lo, gold = smoothstep(.35, .6, md) * (1. - smoothstep(.1, .4, lo)) * smoothstep(0., .2, (l.r - l.b) / m);
            l = mix(l * nm / m, float3(nm), .35 * d1 * d1 / (d1 + .3) / (m + .2) * smoothstep(0., .22, dot(l, L) / m) * (1. - .85 * gold));
        }
    }
    q = pow(clamp(l, 0., 1.), float3(1. / 2.2));
    q += u.con * 1.7 * (q - .45) * q * (1. - q) * 1.4;
    if (u.wh != 0.) q += u.wh * .16 * q * q * q * (u.wh < 0. ? float3(1.) : 1. - q * .35);
    if (u.bk != 0.) { float3 ib = 1. - q; q += u.bk * .13 * ib * ib * ib * ib; }
    if (u.dh > 0.) {
        float A = ba * .55 * u.dh; q = clamp((q - A * .35) / (1. - A * .35), 0., 1.);
        float vv = dot(q, L); q = vv + (q - vv) * (1. + .25 * u.dh);
    } else if (u.dh < 0.) q = mix(q, float3(.62, .64, .66) * (.5 + ba * .6), -u.dh * .32);
    float v = dot(q, L), c = max(q.r, max(q.g, q.b)) - min(q.r, min(q.g, q.b));
    q = v + (q - v) * (1. + (u.sat > 0. ? u.sat * (1.15 - c) * (1. - .6 * k) : u.sat));
    if (rw > 0. && u.rsat != 0.) { float vv = dot(q, L); q = vv + (q - vv) * (1. + u.rsat * rw); }
    // Có phủ film thì bỏ dấu vết máy số: điện thoại tự làm gắt mép và nâng tương phản từng vùng, film thì chi tiết nhỏ nhất mềm dần.
    float old = min(1., amt * 1.2);
    q *= 1. + u.depth * .36 * (1. - .45 * old) * (l0 - ba) / (ba + .3) * (1. - .75 * k);
    q += hs * u.shp * 1.5 * (1. - .75 * k) - hf * u.ana * .12 - (hf * .1 + fine * .07) * old;
    q = clamp(q, 0., 1.);
    c = max(q.r, max(q.g, q.b)) - min(q.r, min(q.g, q.b)); v = dot(q, L);
    if (c > .5 && amt > 0.) { float c2 = .5 + .36 * (1. - exp(-(c - .5) / .36)); q = clamp(v + (q - v) * c2 / c, 0., 1.); }
    float3 qa = q; q = film(lut, q);
    if (u.skp > 0. && amt > 0.) {   // giữ màu da thật khi phủ film
        float ks = skin(qa) * pg;
        if (ks > .01) {
            float ya = dot(qa, L), yb = dot(q, L); float3 ca = qa - ya, cb = q - yb, id = float3(.74, -.16, -.65);
            float la = length(ca), lb = length(cb);
            if (la > .012 && lb > .012) q = yb + normalize(mix(cb / lb, normalize(mix(ca / la, id, .25)), u.skp * ks)) * lb;
        }
    }
    if (u.skp > 0. && amt > 0. && u.hasMask > .5) {   // da rất sẫm nằm trong vùng tối của film: gỡ phần xanh film nhuộm thêm, trừ chỗ vốn đã xanh như áo quần
        float dk = clamp((pg - .2) / .8, 0., 1.) * (1. - smoothstep(.22, .5, dot(qa, L))) * smoothstep(-.08, -.01, qa.r - qa.b);
        float cool = max(0., (q.b - q.r) - min(0., qa.b - qa.r)) * dk * .9;
        float y0 = dot(q, L); q += float3(cool * .55, 0., -cool * .45); q += y0 - dot(q, L);
    }
    if (u.x1 > 0. && u.hasMask > .5) {   // tóc đen phản trời: ánh trời trên tóc qua màu film và bước tăng màu thành lam. Tóc đen trên film quét ra nâu đen trung tính
        float oy = dot(o, L), oc = max(o.r, max(o.g, o.b)) - min(o.r, min(o.g, o.b)), yq = dot(q, L);
        float hw = clamp((pg - .2) / .8, 0., 1.) * (1. - smoothstep(.3, .5, oy)) * (1. - smoothstep(.1, .2, oc)) * (1. - smoothstep(.35, .6, yq)) * (1. - skin(o));
        float lam = q.b - (q.r + q.g) * .5 + .012;      // để lại chút mát rất nhẹ như film chân dung
        if (hw > .01 && lam > 0.) { q += float3(.62, .08, -.75) * lam * hw * u.x1; q += yq - dot(q, L); q = clamp(q, 0., 1.); }
    }
    {   // vàng sáng nằm sát trần: hạ sáng một chút để còn chỗ cho màu, không thì bước nén dưới đây làm hoa vàng nhạt thành kem
        float mx = max(q.r, max(q.g, q.b)), gd = smoothstep(.25, .5, (mx - q.b) / max(mx, 1e-3)) * smoothstep(0., .1, min(q.r, q.g) - q.b) * smoothstep(.6, .85, q.g / max(q.r, 1e-3)) * step(.001, amt);
        q *= mix(1., min(1., .955 / max(mx, 1e-3)), gd);
    }
    {   // nén màu chói về trong gam, giữ nguyên sắc
        float gy = dot(q, L); float3 gk = q - gy; float hu = max(.988 - gy, .002), lw = max(gy - .014, .002);
        float3 gu = max(gk / hu, -gk / lw); float gm = max(gu.r, max(gu.g, gu.b));
        if (gm > .7 && amt > 0.) { float gt = min((gm - .7) / .3, 1.), gf = .7 + .3 * (gt - .42 * gt * gt); q = gy + gk * gf / gm; }
    }
    if (u.skp < 0. && fp > .01) { float yb = dot(q, L); q += fp * (.09 * (1. - smoothstep(0., .3, yb)) - .06 * smoothstep(.62, .95, yb)); }
    if (u.headroom < 1.01) {
        float wc = smoothstep(.93, 1., min(o.r, min(o.g, o.b))) * step(.001, amt);
        if (wc > 0.) q = mix(q, float3(max(q.r, max(q.g, q.b))) * float3(1., .985, .955), wc * .6);
        // tường trắng, mây trắng phải ra trắng giấy ảnh của film đó, không ngả xám bẩn
        float wp = smoothstep(.84, .99, min(o.r, min(o.g, o.b))) * min(1., amt * 1.2);
        if (wp > 0.) q = mix(q, max(q, film(lut, float3(1.)) * .975), wp * .75);
    }
    q = mix(q, float3(.024) + q * float3(.968, .96, .94), u.ana);
    // Quầng đỏ quanh đèn: ánh sáng dội lại từ lưng film, đỏ cam ở rìa, bản thân đèn không bị nhuộm
    float bwk = u.skp < 0. ? 1. : 0.;
    {
        float n0 = clamp(g1.a * .5 + g2.a * .5, 0., 1.), own = clamp(max(0., dot(min(o, 1.), L) - .74) * 3., 0., 1.);
        q = screen3(q, clamp(g2.a, 0., 1.) * float3(1., .72, .46) * u.ana * .16);
        float core = clamp(g1.a * 1.15 - own * .4, 0., 1.), wide = clamp(g2.a - own * .15, 0., 1.);
        float3 src = g1.rgb / max(g1.a, 1e-4);
        float3 tint = mix(mix(float3(.95, .27, .08), src, .18), float3(.42), bwk);
        float3 tw = mix(float3(.80, .36, .17), float3(.42), bwk);
        q = screen3(q, clamp((core * tint * .62 + wide * tw * .5) * u.hal * .9, 0., 1.));
        if (u.bm > 0.) {
            float gw = smoothstep(.45, 1., ba); float3 cl = mix(float3(n0), g2.rgb, .5);
            q = screen3(q, clamp((float3(1., .97, .92) * (gw * gw * .5) + cl * .55) * u.bm, 0., 1.));
        }
    }
    if (u.fd > 0.) { q = float3(.105, .095, .09) * u.fd + q * (1. - u.fd * .2); float vv = dot(q, L); q = vv + (q - vv) * (1. - u.fd * .18); }
    float r = length((p - float2(1.04, .28)) * z) / (max(z.x, z.y) * .62);
    q = screen3(q, mix(float3(1., .45, .17), float3(.6), bwk) * pow(max(0., 1. - r), 1.3) * u.leak * .85);
    r = length((p - .5) * z) / (length(z) * .5); q *= 1. - u.vig * .5 * smoothstep(.45, 1.08, r);
    // Lam Chiều: quầng đỏ cộng lên nền xanh lam hóa tím loang lổ ở mây. Kéo phần tím về lam, vật vốn có màu đậm thì để yên
    if (u.cool > 0.) {
        float ex = max(0., min(q.r, q.b) - q.g) * (1. - smoothstep(.12, .32, max(o.r, max(o.g, o.b)) - min(o.r, min(o.g, o.b)))) * u.cool, yb = dot(q, L);
        q -= float3(ex, 0., ex * .25); q += yb - dot(q, L);
    }
    // hạt film: ba cỡ hạt, đậm nhất ở vùng giữa, ảnh lớn có thêm hạt mịn để không thành đốm
    {
        float gs = mn / 850. * (.6 + u.gz * 1.6); float2 P = p * z / gs; v = clamp(dot(q, L), 0., 1.);
        float ga = u.grain > .001 ? u.grain + u.ana * .22 : 0.;
        if (ga > 0.) {
            float sw = 1. - smoothstep(.15, .7, v), f1 = vn(xoay(P, .79) * 1.9 + 13.) - .5, f3 = vn(xoay(P, .27) * .47 + 57.) - .5;
            float big = smoothstep(1300., 2600., full), f0 = (vn(xoay(P, .61) * 4.3 + 71.) - .5) * .55 + (vn(xoay(P, 1.22) * 8.1 + 19.) - .5) * .4;
            // Đo trên ảnh scan film thật: hạt có nhiều cỡ chồng nhau nên đốm to dần, đậm nhất ở vùng giữa, gần tắt ở vùng sáng.
            // Nút Đậm chất film (mem > 0): đo 120 ảnh ở chỗ phẳng, film thật ít đốm to hơn, vùng tối và vùng giữa hạt gần bằng nhau.
            float roll = smoothstep(0., .08, u.mem), fat = 1. - .55 * roll;
            float gq = (f1 * mix(.5, .25, old) + (amt > 0. ? hat(P * mix(.8, 1., roll)) * .85 : hat(P) * .75) + f3 * mix(.42 * sw, .5, old) * fat + (vn(xoay(P, .52) * .24 + 83.) - .5) * .3 * old * fat + f0 * big) * .95;
            float3 c3 = float3(vn(xoay(P, .35) * 1.1 + 101.), vn(xoay(P, .92) * 1.25 + 203.), vn(xoay(P, 1.31) * .9 + 307.)) - .5;
            if (old > 0.) c3 = mix(c3, c3 * .8 + (float3(vn(xoay(P, .7) * .55 + 151.), vn(xoay(P, .15) * .5 + 251.), vn(xoay(P, 1.1) * .6 + 351.)) - .5) * .55, old);
            c3 -= dot(c3, float3(.3333));
            float3 no = float3(gq) + c3 * (u.skp < 0. ? 0. : mix(.42, .74, old)) * (1. - v * mix(.6, .4, old)) * (1. - .5 * k * old);     // trên da bớt hạt màu, má không loang
            float dark = .22 * (1. - .8 * smoothstep(.28, .42, ga)) * smoothstep(0., .1, v) * (1. - smoothstep(.2, .5, v)) * old;
            float amp = mix(1., mix(1.38, .84, smoothstep(.22, .58, ga)) * (1. - .55 * smoothstep(.6, .9, v)), old);     // máy vốn đã nhiều hạt thì không tăng nữa
            // Đo trên ảnh film chụp bằng máy cơ: vùng tối chỉ có chừng nửa lượng hạt của vùng giữa, bóng đổ nhờ vậy sạch và êm.
            amp *= mix(1., mix(.5, 1., smoothstep(.08, .42, v)), old);
            amp *= mix(1., mix(1.7, .85, smoothstep(.1, .4, v)), roll);
            q += no * ga * amp * .42 * (.1 + 2.6 * v * (1. - v) + dark) * pow(max(full / 800., 1.), .15) * (1. - (.3 - .08 * old) * k);
        }
    }
    q = clamp(q * fm, 0., 1.);
    // ---- thân máy: đèn flash, vệt sáng, bụi ----
    float2 W = z, x = p0 * z;
    if (u.flash > 0.) {
        float H = length(W), d = length(x - W * float2(.5, .45)), a = d / (H * .6);
        a = a < .35 ? mix(.32, .1, a / .35) : mix(.1, 0., min(1., (a - .35) / .65)); a *= u.flash;
        float3 cs = float3(1., .98, .96), D = select(sqrt(q), ((16. * q - 12.) * q + 4.) * q, q <= .25);
        q = mix(q, q + (2. * cs - 1.) * (D - q), a);
        float e = clamp((d - mn * .3) / (H * .62 - mn * .3), 0., 1.);
        q = mix(q, q * float3(.039, .024, .016), e * .55 * u.flash);
    }
    if (u.leakN > 0.) {
        float keep = u.hasProt > .5 ? 1. - prot.sample(lin, p0).r : 1.; float3 s = float3(0.);
        for (int i = 0; i < int(u.leakN); i++) {
            constant float *K = u.lk + i * 8; float d = length(x - float2(K[0], K[1]) * W) / (K[2] * mn);
            // sáng gắt ngay mép film rồi tắt nhanh, càng xa càng ngả đỏ, để không phủ màu cam lên cả góc ảnh
            float h = clamp(1. - d, 0., 1.), a = pow(h, 1.7);
            a *= 1. + .10 * (vn(x / mn * 3. + K[2] * 90.) - .5) * 2.;
            float3 hue = mix(mix(float3(.95, .6, .55), float3(1.05, 1.3, 1.6), h), float3(1.), bwk);
            s = screen3(s, clamp(float3(K[4], K[5], K[6]) * hue, 0., 1.) * clamp(a * K[3], 0., 1.));
        }
        q = screen3(q, s * keep);
    }
    if (u.hasDust > .5) { float4 d = dust.sample(lin, p0); q = q * (1. - d.a) + d.rgb; }
    q += (rnd(in.pos.xy + u.seed) + rnd(in.pos.xy + float2(17.3, 41.9)) - 1.) / 255. * u.outScale;
    return float4(clamp(q, 0., 1.), 1.);
}

// ---- Ghép khung, chữ và đưa lên màn hình ----
struct LayU { float cx, cy, cw, ch, px, py, pw, ph, pr, pg, pb, alpha, hasTop, hasPhoto, vw, vh; };

fragment float4 layerFS(VOut in [[stage_in]], constant LayU &u [[buffer(0)]],
                        texture2d<float> photo [[texture(0)]], texture2d<float> top [[texture(1)]]) {
    float2 q = (in.pos.xy - float2(u.cx, u.cy)) / float2(u.cw, u.ch);       // toạ độ trong khung ảnh hoàn chỉnh
    float2 e = min(q, 1. - q) * float2(u.cw, u.ch); float cov = clamp(min(e.x, e.y) + .5, 0., 1.);
    if (cov <= 0.) discard_fragment();
    float3 c = float3(u.pr, u.pg, u.pb);
    float2 s = (q - float2(u.px, u.py)) / float2(u.pw, u.ph);
    float2 es = min(s, 1. - s) * float2(u.pw * u.cw, u.ph * u.ch); float cp = clamp(min(es.x, es.y) + .5, 0., 1.);
    if (cp > 0.) c = mix(c, photo.sample(lin, s).rgb, cp);
    if (u.hasTop > .5) { float4 o = top.sample(lin, q); c = c * (1. - o.a) + o.rgb; }
    return float4(c, cov * u.alpha);
}

// ---- Xóa phông: mờ như ống kính mở khẩu lớn ----
struct FocusU {
    float a, b, c, d, tx, ty;            // uv ảnh nền -> uv ảnh gốc
    float zx, zy, R, boh;                // cỡ ảnh ở bước này, bán kính vòng mờ lớn nhất (pixel), đốm sáng
    float hasMatte, hasDepth, d0, foot;
    float fx, fy, point, headroom;       // điểm nét đặt bằng tay
    float count, eye;                    // số điểm lấy mẫu của ống kính, độ dẹt của đốm ở góc ảnh
    float front, soft;                   // độ mờ của vật gần nhất phía trước, 1 = ép vùng chói cho đốm sáng còn thấy viền
    float fall;                          // phông tối dần ra góc khi mở khẩu lớn
    float lead;                          // dải nét kéo thêm về phía trước, tới chỗ chân chủ thể chạm đất
    float haze, bend;                    // vùng sáng tỏa mờ; mặt nét cong, giữa ảnh mờ ít hơn rìa
    float mode, gap;                     // 1 = chừa một dải ngang nét, 2 = lia máy; khoảng cách giữa các điểm lấy mẫu
    float far;                           // độ gần lệch chừng này sau chủ thể thì mờ hết cỡ
    float night;                         // ảnh đêm tới mức nào, 0...1
    float foam;                          // kẽ lá, giọt nắng được trả lại độ sáng gấp mấy lần
    float calm;                          // 1 = ảnh không có chủ thể tách riêng (căn phòng, bàn ăn, con phố): vùng nét dày hơn, mờ tăng từ từ
    float dull;                          // trời âm u tới mức nào (Scene.overcast): không có nắng xuyên lá thì đốm mềm như cũ, không thành rừng đĩa
};
constexpr sampler linM(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);

/// Vòng mờ của ống kính tỉ lệ thẳng với độ lệch độ gần. Phông xa nhất luôn mờ đủ, dù chủ thể đứng gần hay xa.
// độ mờ bắt đầu từ 0 với độ dốc 0 rồi mới lên thẳng: chỗ nét chuyển sang mờ êm như ống kính thật, không có một đường gãy (ảnh Fuji X-T30 của Sang)
static float ease(float x) { x = max(x, 0.); if (x >= .3) return x; float t = x / .3; return .3 * t * t * (2. - t); }
static float lensCoc(float d0, float d, float lead, float far, float calm) {
    float e = d0 - d;
    if (e <= 0.) return min(1., ease((-e - .06 - .08 * calm - lead) / (.5 + .3 * calm)));
    // sau chủ thể: lớp giữa mờ vừa, lớp xa nhất mới mờ hết cỡ, nên phông còn thấy nhiều lớp chứ không bệt thành một mảng
    float x = (e - min(.035 + .045 * calm, far * (.18 + .1 * calm))) / far, most = max(1., d0 / far - .18);
    return x < .6 ? ease(x) : min(1., .6 + .4 * pow((x - .6) / (most - .6), .6));
}
/// r: độ mờ của phông tại đây (0..1), g: phần chủ thể giữ nét, tính từ màu theo hệ số của Matting
fragment float4 cocFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> t [[texture(0)]],
                      texture2d<float> matte [[texture(1)]], texture2d<float> depth [[texture(2)]]) {
    float2 z = float2(u.zx, u.zy), p = in.uv, s = aff(p, u.a, u.b, u.c, u.d, u.tx, u.ty); float mn = min(z.x, z.y), m = 0., k, d = u.hasDepth > .5 ? depth.sample(lin, s).r : 0.;
    // dải nét kéo thêm về phía trước là của mặt đất quanh chân; thân cây, cột ở trên cao không được hưởng, nếu không mép của chúng lốm đốm hạt nét
    float lead = u.foot < 1.5 ? u.lead * smoothstep(u.foot - .3, u.foot - .08, s.y) : u.lead;
    bool band = u.mode > .5 && u.mode < 1.5;
    if (!band && u.point > .5) {
        if (u.hasDepth > .5) k = lensCoc(u.d0, depth.sample(lin, s).r, lead, u.far, u.calm);
        else k = smoothstep(.17, .62, length((p - float2(u.fx, u.fy)) * z) / mn);
    } else {
        if (u.hasDepth > .5) k = lensCoc(u.d0, depth.sample(lin, s).r, lead, u.far, u.calm);
        else if (u.foot < 1.5) k = clamp(abs(s.y - u.foot) / (s.y > u.foot ? .3 : .42), .1, 1.);
        else k = 1.;
        if (band) k = smoothstep(.09, .46, abs(p.y - u.fy));
        if (u.hasMatte > .5) {
            float4 q = matte.sample(lin, s); m = smoothstep(.05, .95, dot(q.rgb, saturate(t.sample(lin, p).rgb)) + q.a);
        }
    }
    float side = 0.;
    if (u.hasDepth > .5) {
        // mép giữa một vật gần và phông xa: độ gần chuyển dần nên lướt qua đúng mặt nét, để lại một đường viền sắc. Lấy độ mờ của hai bên bù vào.
        float hi = d, lo = d;
        for (int i = 0; i < 12; i++) {
            float t = float(i) * .5236, r = mn * (i % 3 == 2 ? .02 : i % 3 ? .012 : .006); float2 q = p + float2(cos(t), sin(t)) * r / z;
            float v = depth.sample(lin, aff(q, u.a, u.b, u.c, u.d, u.tx, u.ty)).r; hi = max(hi, v); lo = min(lo, v);
        }
        if (hi > u.d0 && lo < u.d0) k = max(k, min(lensCoc(u.d0, hi, lead, u.far, u.calm), lensCoc(u.d0, lo, lead, u.far, u.calm)));
        // cột, song cửa đứng trước mặt nét: dải chuyển ở mép không thuộc chủ thể, chia hẳn về cột hoặc về phông để không sót vụn nét
        if (u.hasMatte > .5) {
            for (int i = 0; i < 12; i++) {        // mép cột rất gần máy trải rộng, phải với xa hơn mới thấy đủ hai bên, nếu không còn sót vụn đen li ti dọc mép
                float t = float(i) * .5236; float2 q = p + float2(cos(t), sin(t)) * mn * .035 / z;
                float v = depth.sample(lin, aff(q, u.a, u.b, u.c, u.d, u.tx, u.ty)).r; hi = max(hi, v); lo = min(lo, v);
            }
            float on = smoothstep(.07, .17, hi - u.d0 - lead) * smoothstep(.12, .25, hi - lo) * step(lo, u.d0);
            side = on * smoothstep(.3, .6, (d - lo) / max(hi - lo, 1e-3)); 
            // phần chia về cột phải mờ bằng cột: giữ độ mờ của chính nó thì gần bằng không, thành hạt đen sắc dọc thân cây
            k = max(k, on * mix(lensCoc(u.d0, lo, lead, u.far, u.calm), lensCoc(u.d0, hi, lead, u.far, u.calm), side));
        }
    }
    k *= 1. - u.bend * (1. - smoothstep(.12, .85, length((p - .5) * z) / (.5 * length(z))));
    float near = u.hasDepth > .5 ? max(side, smoothstep(.07, .17, d - u.d0 - lead - .08 * u.calm)) * (1. - m) : 0.;      // vật đứng trước chủ thể
    return float4(k, m, near, d);
}

/// Chỉ giữ lại phông, ở ánh sáng tuyến tính. Đèn nhỏ được trả lại độ chói thật để nở thành đốm tròn.
fragment float4 backFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> t [[texture(0)]],
                       texture2d<float> coc [[texture(1)]], texture2d<float> thumb [[texture(2)]], texture2d<float> sparks [[texture(3)]]) {
    float2 z = float2(u.zx, u.zy); float mn = min(z.x, z.y), m = coc.sample(lin, in.uv).g;
    for (int i = 0; i < 8; i++) { float f = float(i) * .7854; m = max(m, coc.sample(lin, in.uv + float2(cos(f), sin(f)) * max(1., mn * .0035) / z).g); }
    float3 o = max(t.sample(lin, in.uv).rgb, 0.); float w = (1. - smoothstep(.03, .35, m)) * (1. - .98 * coc.sample(lin, in.uv).b), lit = step(.9, u.calm) * (1. - saturate(u.night)), hi = smoothstep(.7 + .2 * lit, .98 + .02 * lit, mix(mix(max(o.r, max(o.g, o.b)), dot(o, L), .5), max(o.r, max(o.g, o.b)), saturate(u.night)));      // ban ngày, cánh hoa đỏ hay vải màu rực không phải là đèn: không được chói lên
    float around = dot(thumb.sample(lin, in.uv).rgb, L);
    // ban ngày, vệt sáng dính sát chủ thể (chân chim, khe nắng cạnh tay) là phần của vật chứ không phải đèn: chói lên sẽ thành quầng trắng quanh viền
    float by = 0.; if (hi > 0. && u.hasMatte > .5) { for (int i = 0; i < 8; i++) { float f = float(i) * .7854; by = max(by, coc.sample(lin, in.uv + float2(cos(f), sin(f)) * mn * .016 / z).g); } }
    hi *= 1. - .85 * smoothstep(.2, .8, by) * (1. - saturate(u.night));
    // ánh sáng dồn về đỉnh của mỗi điểm sáng: trên film một kẽ lá là một chấm rất sáng, nở ra thành đĩa mép gọn lòng phẳng.
    // Bù đều cả mảng sáng thì mảng đó nở thành quầng mờ, giữa đặc. Chỉ dồn khi đĩa đủ to; sát mặt nét giữ như cũ để không lóe chấm gắt.
    float big = smoothstep(.35, .75, coc.sample(lin, in.uv).r * u.R / (mn * .0125)) * (1. - saturate(u.night)), lift = 1.;
    if (big > 0.) {      // điểm sáng nổi hẳn lên so với vòng quanh nó (lá bóng nắng, kẽ lá, giọt nước); mảng sáng rộng như trời, tường thì không
        float top = max(o.r, max(o.g, o.b)), nb = 0., low = 9., ring = 0.;
        for (int i = 0; i < 8; i++) {
            float f = float(i) * .7854; float2 d = float2(cos(f), sin(f)) / z;
            float3 q = t.sample(lin, in.uv + d * max(1.5, mn * .0022)).rgb; float e = max(q.r, max(q.g, q.b)); nb = max(nb, e); low = min(low, e);
            float3 v = t.sample(lin, in.uv + d * max(3.5, mn * .0055)).rgb; ring += max(v.r, max(v.g, v.b)) / 8.;
        }
        float spot = smoothstep(.04, .15, top - ring) * smoothstep(.65, .92, top) * (1. - smoothstep(.65, .85, around));      // nền quanh đã sáng trắng (gối, giấy in chữ đen): viền sáng do làm nét của máy ảnh cạnh nét chữ không phải kẽ lá, dồn sáng sẽ thành quầng kem quanh chữ (caycanh1_ongcham)
        //      // chỉ chỗ thật chói: trời âm u lá sáng vừa không thành rừng đốm (xedap0 đốm giảm 70%, ảnh nắng giảm 25%; lượt 339: bộ lá nắng gần như y nguyên, số đốm 66 xuống 63)
        // đỉnh thật: sáng hơn mọi điểm quanh nó. Mảng cháy trắng thì mọi điểm bằng nhau, chỉ lấy phần lõi, mép mảng nhường sáng cho lõi
        float peak = max(smoothstep(0., .02, top - nb), smoothstep(-.02, 0., top - nb) * smoothstep(.85, .98, low / max(top, 1e-3)));
        lift = mix(1., mix(.3, 6., peak), spot * big * (1. - u.dull));
    }
    float3 l = pow(o, float3(2.2)) * (1. + u.boh * 16. * hi * hi * (1. - smoothstep(.3, .72, around))) * lift;
    l *= mix(float3(1.), float3(1.08, 1., .74), saturate((lift - 1.) / 2.));      // kẽ lá dồn sáng ngả kem như film (chuẩn xanh/đỏ .93; .985 khi chưa có, .975 với 1.03/.89 lượt 378)
    if (u.foam > 0.) {      // kẽ lá, giọt nắng: lòng đốm ngả kem như trên film
        float g = sparks.sample(lin, aff(in.uv, u.a, u.b, u.c, u.d, u.tx, u.ty)).r; float3 c = pow(o, float3(2.2));
        // sát mặt nét đĩa còn nhỏ: bù ít theo diện tích đĩa, không thì thành chấm trắng gắt ngay quanh chủ thể
        float x = coc.sample(lin, in.uv).r * u.R / (mn * .0125), grow = x < 1. ? x * x : min(x, 3.);
        // trên film, kẽ lá sáng hơn hẳn mảng lá quanh nó nên đĩa nở ra mép gọn, lòng phẳng như bong bóng. Mảng sáng rộng quanh điểm lóe mà giữ nguyên
        // thì nó nở thành quầng mờ đè lên đĩa, mép nhòe và giữa đốm đặc lại. Đĩa đủ to mới hạ mảng đó, chỗ nét giữ nguyên.
        float ring = g; for (int i = 0; i < 8; i++) { float f = float(i) * .7854 + .39; ring = max(ring, sparks.sample(lin, aff(in.uv + float2(cos(f), sin(f)) * mn * .0045 / z, u.a, u.b, u.c, u.d, u.tx, u.ty)).r); }
        l *= 1. - .7 * smoothstep(.06, .3, ring) * smoothstep(.35, .8, max(o.r, max(o.g, o.b))) * smoothstep(.35, .75, x);
        float y = dot(c, L); float3 cream = mix(float3(1.26, 1., .42), float3(1.12, 1., .72), smoothstep(.55, .95, pow(y, .4545)));      // đốm yếu ngả vàng, đốm mạnh gần trắng
        l += u.foam * grow * g * g * mix(c, y * cream, .8 * (1. - saturate(u.night)));
    }
    // Ảnh đêm: đèn cháy trắng thật ra sáng gấp nhiều lần mức máy ghi được. Trả lại phần đó thì đốm to vẫn trong và sáng, không xỉn thành xám.
    float clip = smoothstep(.9, 1., max(o.r, max(o.g, o.b)));
    if (clip * u.night > 0.) {      // độ sáng quanh đèn đo ở một vòng rộng hơn bóng đèn, để đèn đường to vẫn được tính là đèn
        float ring = 0.; for (int i = 0; i < 8; i++) { float f = float(i) * .7854; ring += dot(thumb.sample(lin, in.uv + float2(cos(f), sin(f)) * mn * .07 / z).rgb, L) / 8.; }
        l += pow(o, float3(2.2)) * u.night * u.boh * 36. * clip * clip * (1. - smoothstep(.3, .7, min(around, ring)));
    }
    return float4(l * w, w);
}

/// O: điểm lấy mẫu theo hình đốm sáng của ống kính (Lens.samples)
fragment float4 lensFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], constant float4 *O [[buffer(1)]], texture2d<float> back [[texture(0)]], texture2d<float> coc [[texture(1)]]) {
    float2 z = float2(u.zx, u.zy), p = in.uv; float R = coc.sample(lin, p).r * u.R;
    if (R < .5) { float4 s = back.sample(linM, p, level(0.)); return s.a > 1e-3 ? float4(s.rgb / s.a, 1.) : float4(0.); }
    float4 hs = back.sample(linM, p, level(max(0., log2(R * u.gap) + 2.)));
    float hot = smoothstep(.2, .4, max(hs.r, max(hs.g, hs.b)) / max(hs.a, 1e-3)) * (1. - u.dull);      // chỗ phông tối, phẳng (cột, tường) lấy mẫu ở mức thô như cũ cho mịn, khỏi lấm tấm (trasua0, lượt 331); chỗ có nắng lá lấy mẫu mịn cho mép đĩa gọn
    float lod = max(0., log2(R * u.gap) - mix(.2, mix(1.3, .5, smoothstep(2.5, 6., R * u.gap)), hot));      // lấy mẫu ở mức ảnh mịn hơn: mép đĩa gọn như bong bóng trên film (lượt 328, mô phỏng khớp ảnh dựng)
    float2 eye = (p - .5) * z / length(z) * u.eye;     // ra gần góc, đốm sáng dẹt dần như mắt mèo
    float4 s = float4(0.); float3 tone = float3(1e-5); float full = 0.;
    // mỗi điểm ảnh dịch bộ điểm lấy mẫu một chút theo hướng riêng: lấy mẫu mịn cho mép đĩa gọn mà không thành vân chấm, bước làm mịn sau cùng gộp lại. Dịch chứ không xoay để đốm lục giác, trái tim giữ hình. Lượt 331: hết vân chấm trên đĩa lớn (hoahong0 Bong bóng max) mà mép vẫn gọn
    float a = fract(52.9829189 * fract(dot(p * z, float2(.06711056, .00583715)))) * 6.2832; float2 jit = float2(cos(a), sin(a)) * .5 * u.gap * (u.mode > 1.5 ? 0. : 1.);
    for (int i = 0; i < int(u.count); i++) {
        float2 o = O[i].xy + jit;
        if (u.eye > 0. && length(o + eye) > 1.08) continue;
        float2 q = p + o * R / z; float r = length(o) * R;
        float rq = coc.sample(lin, q).r * u.R;
        float4 c = back.sample(linM, q, level(lod)) * O[i].z * smoothstep(-1.5, 1.5, rq - r * .92 + 1.);
        // điểm mờ hơn hẳn chỗ này thì ánh sáng của nó trải ra một đĩa rộng hơn, phần rơi vào đây ít đi: đốm nắng phía sau không gặm vào song cửa, cành cây ở lớp giữa
        full += c.a; float thin = min(1., 1.2 * R / max(rq, .5)); c *= thin * thin;
        if (thin < .95) { float top = max(c.r, max(c.g, c.b)), most = c.a * mix(1., 12., smoothstep(.6, .95, thin)); if (top > most) c.rgb *= most / top; }      // và không mang theo độ chói của đốm
        float3 e = 1. + O[i].w * float3(.3, .3, -1.);      // viền đốm ngả vàng nhẹ
        s += float4(c.rgb * e, c.a); tone += c.a * e;
    }
    s.rgb *= max(s.a, 1e-5) / tone;      // chia lại cho đều: mảng phông phẳng giữ nguyên màu, chỉ mép đốm có viền
    s *= full / max(s.a, 1e-5);
    if (s.a < 1.) { float4 far = back.sample(linM, p, level(lod + 3.)); s += far * (1. - s.a); }
    return s.a > 1e-4 ? float4(s.rgb / s.a, 1.) : float4(0.);
}
/// Lấp các khe giữa những điểm lấy mẫu, đốm sáng thành đĩa đều màu.
fragment float4 fillFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> t [[texture(0)]], texture2d<float> coc [[texture(1)]]) {
    float2 z = float2(u.zx, u.zy), p = in.uv; float r = coc.sample(lin, p).r * u.R * u.gap * mix(.55, 1.1, u.dull); float4 s = t.sample(lin, p);      // .55: mép đốm nắng gọn thêm chút mà không lấm tấm lại (lượt 348)
    if (r < .5) return s;
    for (int i = 0; i < 14; i++) { float f = float(i) + .5; s += t.sample(lin, p + gold(f, 1.3) * sqrt(f / 14.) * r / z); }
    return s.a > 1e-4 ? float4(s.rgb / s.a, 1.) : float4(0.);
}

// Vật đứng trước chủ thể: tách ra một lớp riêng rồi làm nhòe cả viền
fragment float4 frontSrcFS(VOut in [[stage_in]], texture2d<float> t [[texture(0)]], texture2d<float> coc [[texture(1)]]) {
    float w = coc.sample(lin, in.uv).b; return float4(pow(max(t.sample(lin, in.uv).rgb, 0.), float3(2.2)) * w, w);
}
fragment float4 frontFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> src [[texture(0)]], texture2d<float> coc [[texture(1)]], texture2d<float> depth [[texture(2)]]) {
    float2 z = float2(u.zx, u.zy), p = in.uv; float m = coc.sample(lin, p).g;
    float own = m > .01 ? depth.sample(lin, aff(p, u.a, u.b, u.c, u.d, u.tx, u.ty)).r : 0.;
    float4 s = float4(0.);
    for (int pass = 0; pass < 2; pass++) {     // vòng rộng cho vật mờ nhiều, vòng hẹp cho vật mờ ít
        int n = pass == 0 ? 72 : 36; float R = max(1.5, u.R * u.front * (pass == 0 ? 1. : .3)), lod = max(0., log2(R * 1.77 / sqrt(float(n))) - .9), lo = u.R * u.front * .3; float4 a = float4(0.);
        for (int i = 0; i < n; i++) {
            float f = float(i) + .5, r = sqrt(f / float(n)); float2 q = p + gold(f, 0.) * r * R / z; float4 c = coc.sample(lin, q);
            float rq = max(1.5, c.r * u.R); if (pass == 0 ? rq < lo : rq >= lo) continue;
            float w = smoothstep(-1.5, 1.5, rq - r * R) * min(R * R / (rq * rq), 12.);
            if (m > .01) w *= mix(1., smoothstep(.05, .13, c.a - own), m);
            a += src.sample(linM, q, level(lod)) * w;
        }
        s += a / float(n);
    }
    return s;
}

/// Trộn thêm các điểm lấy mẫu bên cạnh, mép vật mờ phía trước không còn gợn vân.
fragment float4 frontFillFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> t [[texture(0)]]) {
    float2 z = float2(u.zx, u.zy); float r = max(2., u.R * u.front * .22); float4 s = t.sample(lin, in.uv); float k = 1.;
    for (int i = 0; i < 26; i++) { float q = (float(i) + .5) / 26., w = 1. - .6 * q; s += t.sample(lin, in.uv + gold(float(i) + .5, .7) * sqrt(q) * r / z) * w; k += w; }
    return s / k;
}

// Vẽ từng ngọn đèn theo hình của ống kính
struct BulbOut { float4 pos [[position]]; float2 uv, at, eye; float3 c; float edge, rim, core, k, line; };
vertex BulbOut bulbVS(uint v [[vertex_id]], uint n [[instance_id]], constant FocusU &u [[buffer(0)]], constant float2 *O [[buffer(1)]], constant float4 *B [[buffer(2)]], texture2d<float> coc [[texture(0)]]) {
    float2 z = float2(u.zx, u.zy), at = B[n * 2].xy; float4 q = coc.sample(lin, at, level(0.)); float R = q.r * u.R;
    float show = smoothstep(3., 9., R) * (1. - smoothstep(.1, .4, q.g)) * step(-.1, min(at.x, at.y)) * step(max(at.x, at.y), 1.1);
    int i = v / 3, c = v % 3; BulbOut o; o.edge = c == 0 ? 0. : 1.;
    float2 p = c == 0 ? float2(0.) : O[(i + c - 1) % 90] * 1.04;
    o.at = p; o.eye = (at - .5) * z / length(z) * u.eye * 1.6; o.eye *= min(1., 1.05 / max(length(o.eye), 1e-3));
    o.uv = at + p * R * (show > 0. ? 1. : 0.) / z; o.pos = float4(o.uv.x * 2. - 1., 1. - o.uv.y * 2., 0., 1.);
    o.c = B[n * 2 + 1].rgb * show; o.rim = B[n * 2].z; o.core = B[n * 2].w; o.k = q.r; o.line = B[n * 2 + 1].w; return o;
}
fragment float4 bulbFS(BulbOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> coc [[texture(0)]]) {
    float e = in.edge * 1.04; if (u.eye > .01) e = max(e, length(in.at + in.eye) / 1.08);      // ra góc ảnh đốm bị ống kính cắt thành mắt mèo
    float w = max(fwidth(in.edge), 1e-4), g = max(in.line, w * .7);
    float3 x = e * float3(1.012, 1., .988), y = (x - 1. + 1.5 * g) / g;                                  // viền ngả màu rất nhẹ như thấu kính thật
    float3 a = (in.core * (.8 + .35 * e * e) + in.rim * exp(-y * y) * float3(1.05, 1., .8)) * (1. - smoothstep(float3(1. - w - in.line), float3(1. + w), x));      // mép đốm tan dần, viền ngả vàng nhẹ như ảnh film
    return float4(in.c * a * smoothstep(.1, .6, coc.sample(lin, in.uv).r / max(in.k, 1e-3)), 0.);
}

/// Ghép chủ thể nét lên phông mờ. Mép tóc: gỡ màu phông cũ lẫn trong sợi tóc rồi thay bằng phông mới.
fragment float4 focusFS(VOut in [[stage_in]], constant FocusU &u [[buffer(0)]], texture2d<float> t [[texture(0)]],
                        texture2d<float> coc [[texture(1)]], texture2d<float> back [[texture(2)]], texture2d<float> soft [[texture(3)]], texture2d<float> front [[texture(4)]], texture2d<float> thumb [[texture(5)]]) {
    float3 o = max(t.sample(lin, in.uv).rgb, 0.); float4 k = coc.sample(lin, in.uv); float a = k.g;
    float3 l = max(soft.sample(lin, in.uv).rgb, 0.); float m0 = max(l.r, max(l.g, l.b)), kn = .85 * max(1., u.headroom);
    if (u.soft > .5 && m0 > kn) l *= (kn + .3 * (1. - exp(-(m0 - kn) / .3))) / m0;
    float m = max(l.r, max(l.g, l.b)), top = max(1., u.headroom);
    if (m > top) l = mix(l * top / m, float3(top), .3 * smoothstep(1., 6., m / top));
    float2 c = (in.uv - .5) * 2.; float edge = dot(c, c) * .5;
    l *= 1. - u.fall * edge * (1.5 - .5 * edge);
    float3 B = pow(l, float3(1. / 2.2)), near = o;
    if (a > .001) {
        float4 s = back.sample(linM, in.uv, level(3.)); s += back.sample(linM, in.uv, level(5.)) * .05;
        if (s.a > .004) near = mix(o, pow(min(s.rgb / s.a, float3(top)), float3(1. / 2.2)), smoothstep(0., .35, a) * smoothstep(.004, .05, s.a));
    }
    float on = smoothstep(.35, 1.6, k.r * u.R);
    float3 r = max(o + (1. - a) * on * (B - near), 0.);
    if (a > .85) {            // mép chủ thể chụp bằng film không sắc như dao cắt: ánh sáng phông lấn nhẹ vào một dải rất mảnh. Sợi tóc mảnh thì để yên.
        float2 z = float2(u.zx, u.zy); float mean = 0., wide = 0.;
        for (int i = 0; i < 12; i++) {
            float4 q = coc.sample(lin, in.uv + gold(float(i) + .5, 0.) * sqrt((float(i) + .5) / 12.) * max(1., .0026 * min(z.x, z.y)) / z); mean += q.g / 12.; wide = max(wide, q.r * (1. - q.g));
        }
        float w = .8 * (1. - mean) * smoothstep(.4, .6, mean) * smoothstep(.85, 1., a) * smoothstep(1.5, 6., wide * u.R);
        r = mix(r, B, w);
    }
    if (u.front > .02) {      // vật phía trước mờ mềm, viền nhòe chồm lên cả chủ thể
        float4 f = front.sample(lin, in.uv);
        if (f.a > .003) r = mix(r, pow(max(f.rgb / f.a, 0.), float3(1. / 2.2)), smoothstep(0., 1., min(f.a, 1.)));
    }
    if (u.haze > .01) {       // ống kính cổ mở hết khẩu: vùng sáng tỏa một lớp sương mỏng, lan cả lên chủ thể
        float2 z = float2(u.zx, u.zy); float3 h = float3(0.);
        for (int i = 0; i < 24; i++) {
            float q = (float(i) + .5) / 24.; float3 c = pow(saturate(thumb.sample(lin, in.uv + gold(float(i) + .5, 0.) * sqrt(q) * .07 * min(z.x, z.y) / z).rgb), float3(2.2));
            h += c * smoothstep(.12, .75, dot(c, L)) * (1.3 - .6 * q);
        }
        float3 x = pow(min(r, float3(top)), float3(2.2)); h *= u.haze * .32 / 24.;
        r = max(r, pow(x + h * max(0., 1. - max(x.r, max(x.g, x.b)) * .85), float3(1. / 2.2)));
    }
    return float4(r, 1.);
}
