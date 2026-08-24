#include <metal_stdlib>
using namespace metal;

inline float talkingHeadSoftBox(
    float2 uv, float left, float top, float right, float bottom, float feather)
{
    const float horizontal = min(uv.x - left, right - uv.x);
    const float vertical = min(uv.y - top, bottom - uv.y);
    const float2 ramp = clamp(float2(horizontal, vertical) / feather, 0.0, 1.0);
    return ramp.x * ramp.x * ramp.y * ramp.y;
}

/// V2.8 outputs planar FP16 flow(2), replacement mask(1), correction RGB(3)
/// and local detail RGB(3).
kernel void composeTalkingHeadV28(
    device const half *fields [[buffer(0)]],
    texture2d<half, access::sample> baseImage [[texture(0)]],
    texture2d<half, access::write> outputImage [[texture(1)]],
    uint2 position [[thread_position_in_grid]])
{
    const uint width = outputImage.get_width();
    const uint height = outputImage.get_height();
    if (position.x >= width || position.y >= height) return;

    constexpr sampler linearSampler(coord::normalized, address::clamp_to_edge, filter::linear);
    const uint planeSize = width * height;
    const uint offset = position.y * width + position.x;
    const float2 flow = float2(float(fields[offset]), float(fields[planeSize + offset]));
    const float replaceMask = float(fields[2 * planeSize + offset]);
    const float3 correction = float3(
        float(fields[3 * planeSize + offset]),
        float(fields[4 * planeSize + offset]),
        float(fields[5 * planeSize + offset])
    );
    const float3 detail = float3(
        float(fields[6 * planeSize + offset]),
        float(fields[7 * planeSize + offset]),
        float(fields[8 * planeSize + offset])
    );
    const float2 uv = (float2(position) + 0.5) / float2(width, height);
    const float3 warped = float3(baseImage.sample(linearSampler, uv + 0.5 * flow).rgb);
    const float eyes = talkingHeadSoftBox(uv, 0.20, 0.20, 0.80, 0.52, 0.045);
    const float mouth = talkingHeadSoftBox(uv, 0.28, 0.47, 0.72, 0.79, 0.045);
    const float3 composed = clamp(
        warped + replaceMask * correction + max(eyes, mouth) * detail,
        0.0, 1.0
    );
    outputImage.write(half4(half3(composed), half(1.0)), position);
}
