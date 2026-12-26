#include <metal_stdlib>
using namespace metal;

// Chụp chồng hai ảnh lên một tấm: hai lần phơi cộng ánh sáng với nhau trên cùng một khung phim, chỗ rất sáng thì nén êm.
static float3 lin2(float3 c) { return select(pow((c + 0.055) / 1.055, 2.4), c / 12.92, c <= 0.04045); }
static float3 gam2(float3 c) { return select(1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055, c * 12.92, c <= 0.0031308); }

/// `under` phủ kín khung của `over` nếu hai ảnh khác tỉ lệ.
kernel void twiceCS(texture2d<float> under [[texture(0)]], texture2d<float> over [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], uint2 id [[thread_position_in_grid]]) {
    if (id.x >= out.get_width() || id.y >= out.get_height()) return;
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float2 z = float2(out.get_width(), out.get_height()), p = (float2(id) + 0.5) / z - 0.5;
    float r = z.x / z.y, ru = float(under.get_width()) / under.get_height(), ro = float(over.get_width()) / over.get_height();
    float2 ku = ru > r ? float2(r / ru, 1) : float2(1, ru / r), ko = ro > r ? float2(r / ro, 1) : float2(1, ro / r);
    float3 a = lin2(saturate(under.sample(s, p * ku + 0.5).rgb)) * 0.92, b = lin2(saturate(over.sample(s, p * ko + 0.5).rgb)) * 0.92;
    out.write(float4(gam2(saturate((1 - (1 - a) * (1 - b)) / 0.9936)), 1), id);
}
