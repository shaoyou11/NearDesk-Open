#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] half4 deskLens(float2 position, SwiftUI::Layer layer, float2 center,
                                float2 size, float strength) {
    float2 local = position - center;
    float radius = size.y * 0.5;
    float extent = max(0.0, size.x * 0.5 - radius);
    float2 normal = local - float2(clamp(local.x, -extent, extent), 0);
    float r = length(normal);
    float depth = radius - r;
    if (depth <= 0.0) return layer.sample(position);
    normal /= max(0.001, r);
    float rim = smoothstep(0.0, 2.0, depth) * (1.0 - smoothstep(2.0, 8.0, depth));
    float2 uv = position - strength * (local * 0.072 * smoothstep(0.0, 6.0, depth) + normal * rim * 3.4);
    return layer.sample(uv);
}
