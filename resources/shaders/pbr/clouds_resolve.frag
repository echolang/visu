#version 450

// Gathers the clouds' march over frames: a texel marched now is blended over what stood there last
// frame, the other three of its block keep that, found again through the eye's turn and the wind.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/screen.glsl"
#include "visu/cloud_look.glsl"
#define VISU_CLOUD_SLOT 0
#define VISU_CLOUD_MAP_SLOT 2
#define VISU_CLOUD_SHAPE_SLOT 3
#include "visu/clouds.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_now;
layout(set = 1, binding = 1) uniform sampler2D u_before;

void main()
{
    ivec2 px = ivec2(gl_FragCoord.xy);
    ivec2 most = ivec2(u_cloud_size.zw) - 1;
    ivec2 block = min(px / 2, most);
    ivec2 marched = ivec2(u_cloud_march.zw);

    // this frame's texels round it: their range, and a blend of them by distance
    vec4 low = vec4(65504.0);
    vec4 high = vec4(-1.0);
    vec4 sum = vec4(0.0);
    float total = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            ivec2 q = clamp(block + ivec2(x, y), ivec2(0), most);
            vec4 s = texelFetch(u_now, q, 0);
            if (s.a < 0.0) {
                continue;
            }
            low = min(low, s);
            high = max(high, s);
            vec2 d = vec2(q * 2 + marched - px);
            float w = exp(-0.4 * dot(d, d));
            sum += s * w;
            total += w;
        }
    }
    if (total <= 0.0) {
        fragment_color = vec4(0.0, 0.0, 0.0, -1.0);
        return;
    }
    vec4 spread = sum / total;
    fragment_color = spread;
    if (u_cloud_eye_before.w < 0.5) {
        return;
    }

    vec3 dir = cloud_look(v_uv);
    float middle = (u_cloud_layer.x + 0.4 * u_cloud_layer.y - u_cloud_eye.y) / max(dir.y, 0.03);
    vec3 rel = u_cloud_eye.xyz + dir * middle - vec3(u_cloud_drift.x, 0.0, u_cloud_drift.y) - u_cloud_eye_before.xyz;
    vec4 clip = u_cloud_previous * vec4(u_cloud_camera_before.xyz + rel, 1.0);
    if (clip.w <= 1e-4) {
        return;
    }
    vec2 uv = uv_from_ndc(clip.xy / clip.w);
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        return;
    }
    // read between texels only when the view moved: a still sky keeps its texels sharp
    vec2 at = uv * u_cloud_size.xy;
    if (distance(at, gl_FragCoord.xy) < 0.05) {
        uv = gl_FragCoord.xy / u_cloud_size.xy;
    }
    vec4 before = textureLod(u_before, uv, 0.0);
    // the land stood there; some of the four read may have
    if (before.a < 0.0) {
        return;
    }
    vec4 slack = (high - low) * 0.35 + vec4(0.02);
    before = clamp(before, max(low - slack, vec4(0.0)), high + slack);
    bool fresh = px - block * 2 == marched;
    fragment_color = fresh ? mix(before, texelFetch(u_now, block, 0), u_cloud_drift.z) : before;
}
