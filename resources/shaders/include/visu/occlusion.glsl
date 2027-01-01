/**
 * Whether something lies wholly behind this frame's occluders (visu::graphics::Occlusion). A box is
 * hidden when its nearest point is farther than the farthest occluder over its whole rectangle on
 * screen. A pyramid texel holds the farthest depth of its texels and the ones round them, so what
 * the smaller occluder picture gets wrong at an edge or on a slope only ever shows more.
 */
#ifndef VISU_OCCLUSION_GLSL
#define VISU_OCCLUSION_GLSL

#include "visu/screen.glsl"
#include "visu/occlusion_levels.glsl"

layout(std140, set = 0, binding = 2) uniform OcclusionParams {
    // the projection-view the occluders were drawn with, jitter included
    mat4 u_occlusion_view;
    // xy the size of the occluders' depth, z levels
    ivec4 u_occlusion_size;
};

layout(set = 1, binding = 7) uniform sampler2D u_occlusion;

bool occlusion_hides(vec3 lo, vec3 hi)
{
    vec4 base = u_occlusion_view * vec4(lo, 1.0);
    vec4 ex = u_occlusion_view[0] * (hi.x - lo.x);
    vec4 ey = u_occlusion_view[1] * (hi.y - lo.y);
    vec4 ez = u_occlusion_view[2] * (hi.z - lo.z);
    vec2 least = vec2(1e30);
    vec2 most = vec2(-1e30);
    float near = 1.0;
    for (uint i = 0u; i < 8u; i++) {
        vec4 c = base;
        if ((i & 1u) != 0u) {
            c += ex;
        }
        if ((i & 2u) != 0u) {
            c += ey;
        }
        if ((i & 4u) != 0u) {
            c += ez;
        }
        // before the near plane there is no rectangle
        if (c.z <= 0.0 || c.w <= 0.0) {
            return false;
        }
        vec3 ndc = c.xyz / c.w;
        least = min(least, ndc.xy);
        most = max(most, ndc.xy);
        near = min(near, ndc.z);
    }

    ivec2 size = u_occlusion_size.xy;
    // ndc y runs up, texels down
    vec2 from = uv_from_ndc(vec2(least.x, most.y)) * vec2(size);
    vec2 to = uv_from_ndc(vec2(most.x, least.y)) * vec2(size);
    ivec2 a = ivec2(clamp(floor(from), vec2(0.0), vec2(size - 1)));
    ivec2 b = ivec2(clamp(floor(to), vec2(0.0), vec2(size - 1)));

    // the finest level where the rectangle meets 2 x 2 texels at most
    int span = max(b.x - a.x, b.y - a.y);
    int shift = span > 1 ? findMSB(uint(span - 1)) + 1 : 1;
    if (shift > 1 && all(lessThanEqual((b >> (shift - 1)) - (a >> (shift - 1)), ivec2(1)))) {
        shift -= 1;
    }
    shift = min(shift, u_occlusion_size.z);
    ivec2 at = occlusion_level_at(size, shift - 1);
    ivec2 p = a >> shift;
    ivec2 q = b >> shift;
    float far = max(
        max(texelFetch(u_occlusion, at + p, 0).r, texelFetch(u_occlusion, at + q, 0).r),
        max(texelFetch(u_occlusion, at + ivec2(p.x, q.y), 0).r, texelFetch(u_occlusion, at + ivec2(q.x, p.y), 0).r)
    );

    // two thousandths of the distance for what is drawn a little nearer than it stands
    return (1.0 - near) * 1.002 + 2.0e-7 < 1.0 - far;
}

#endif
