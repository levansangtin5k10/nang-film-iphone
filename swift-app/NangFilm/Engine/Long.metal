#include <metal_stdlib>
using namespace metal;

// Chụp phơi sáng: cộng dồn nhiều khung hình theo ánh sáng thật (tuyến tính), rồi tráng ra một ảnh.
struct LongU { float a, b, x, y; uint w, h, tw, th; };
struct LongD { float n, cut; uint w, h, tw, th; float secs; };     // secs: đã phơi bao nhiêu giây

static inline float3 toLin(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
static inline float3 toGam(float3 c) { return select(1.055 * pow(max(c, 1e-6), 1.0 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }
// Đèn xe bị cháy trắng trong từng khung: ánh sáng thật mạnh hơn mức ghi được. Ước lượng phần mạnh hơn đó tăng dần theo độ sáng, không đặt ngưỡng,
// nên lõi đèn sáng nhất, quầng quanh đèn và mặt đường hắt sáng nhạt dần. Chỉnh theo video đường đêm có xe chạy thật.
static inline float over(float m) { return 6.0 * m * m * m * m * m; }

// Khung lệch nửa điểm ảnh mà lấy mẫu thẳng thì cộng 90 khung lại bị mềm; lấy mẫu bậc ba (Catmull-Rom, 9 lần đọc) giữ được nét.
static inline float3 crisp(texture2d<float> t, sampler s, float2 q, float2 z) {
    float2 b = floor(q - 0.5) + 0.5, f = q - b;
    float2 w0 = f * (-0.5 + f * (1 - 0.5 * f)), w1 = 1 + f * f * (-2.5 + 1.5 * f), w2 = f * (0.5 + f * (2 - 1.5 * f)), w3 = f * f * (-0.5 + 0.5 * f), w = w1 + w2;
    float2 p0 = (b - 1) / z, p1 = (b + w2 / w) / z, p3 = (b + 2) / z;
    float3 c = (t.sample(s, float2(p0.x, p0.y)).rgb * w0.x + t.sample(s, float2(p1.x, p0.y)).rgb * w.x + t.sample(s, float2(p3.x, p0.y)).rgb * w3.x) * w0.y;
    c += (t.sample(s, float2(p0.x, p1.y)).rgb * w0.x + t.sample(s, float2(p1.x, p1.y)).rgb * w.x + t.sample(s, float2(p3.x, p1.y)).rgb * w3.x) * w.y;
    c += (t.sample(s, float2(p0.x, p3.y)).rgb * w0.x + t.sample(s, float2(p1.x, p3.y)).rgb * w.x + t.sample(s, float2(p3.x, p3.y)).rgb * w3.x) * w3.y;
    return saturate(c);
}

kernel void longAddCS(texture2d<float> src [[texture(0)]], device float4 *sum [[buffer(0)]], constant LongU &u [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 z = float2(u.w, u.h), c = z * 0.5, p = float2(id) + 0.5 - c; float S = min(z.x, z.y);
    float2 q = p + u.a * p + u.b * float2(-p.y, p.x) + float2(u.x, u.y) * S + c;
    float3 l = toLin(crisp(src, s, q, z));
    sum[id.y * u.w + id.x] += float4(l, over(max3(l.r, l.g, l.b)));
}
// Màu của phần sáng dư, chỉ cần nửa cỡ. Đèn màu bị cháy thì nhạt hơn thật (đỏ ngả cam, cam ngả vàng) nên trả lại độ đậm; đèn trắng giữ nguyên.
kernel void longTintCS(texture2d<float> src [[texture(0)]], device half4 *tint [[buffer(0)]], constant LongU &u [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 z = float2(u.w, u.h), c = z * 0.5, p = float2(id) * 2 + 1 - c; float S = min(z.x, z.y);
    float2 q = p + u.a * p + u.b * float2(-p.y, p.x) + float2(u.x, u.y) * S + c;
    float3 l = toLin(src.sample(s, q / z).rgb);
    float m = max3(l.r, l.g, l.b); float3 q0 = l / max(m, 1e-5); float sat = 1 - min3(q0.r, q0.g, q0.b);
    tint[id.y * u.tw + id.x] += half4(half3(over(m) * pow(q0, 1 + 2.5 * sat * sat)), 0);
}
kernel void longDevCS(texture2d<float, access::write> out [[texture(0)]], device const float4 *sum [[buffer(0)]], device const half4 *tint [[buffer(1)]], constant LongD &u [[buffer(2)]], uint2 id [[thread_position_in_grid]]) {
    float2 o = float2(out.get_width(), out.get_height()), z = float2(u.w, u.h);
    float2 step = z * (1 - 2 * u.cut) / o, at = z * u.cut + float2(id) * step;
    int k = clamp(int(round(step.x)), 1, 4); float4 t = 0;      // bản xem trước nhỏ hơn thì lấy trung bình vài điểm
    for (int j = 0; j < k; j++) for (int i = 0; i < k; i++) { uint2 q = min(uint2(at) + uint2(i, j), uint2(u.w - 1, u.h - 1)); t += sum[q.y * u.w + q.x]; }
    t /= float(k * k) * u.n;
    float3 A = t.rgb; float mA = max3(A.r, A.g, A.b);
    // chỗ sáng đều suốt lúc chụp (biển hiệu, đèn đường) thì trung bình đã đúng, phần dư bằng 0; chỉ đèn vụt qua mới thêm sáng.
    // Phơi lâu hơn thì một chiếc xe chiếm ít thời gian hơn, bù lại một phần để vệt không chìm mất.
    float more = max(0.0, t.a - over(mA) - 0.004) * 3.0 * sqrt(max(u.secs, 0.1) / 8.0);
    if (more > 0) {
        float2 g = max((at + 0.5) * 0.5 - 0.5, 0.0), f = fract(g); int2 q = int2(g), e = int2(u.tw, u.th) - 1; float3 c = 0;
        for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++) { int2 r = min(q + int2(i, j), e); c += float3(tint[r.y * int(u.tw) + r.x].rgb) * (i ? f.x : 1 - f.x) * (j ? f.y : 1 - f.y); }
        float m = max3(c.r, c.g, c.b); c = m > 1e-5 ? c / m : float3(1);
        // giữ đúng màu đèn, chỉ lõi rất sáng mới ngả trắng dần như trên phim
        float k = 0.6 * exp(-0.25 * more); A += (1 - A) * mix(1 - exp(-c * more), c * (1 - exp(-more)), k);
    }
    out.write(float4(toGam(saturate(A)), 1), id);
}
