/**
 * The rays pixels send (visu::graphics::GiGather): one for every 2 x 2 of them, off the surface of the
 * first, the more the straighter. Whoever asks for ray `p` of a frame gets the same one. Needs
 * visu/gi_world.glsl and the G-buffer's position and normal at textures 0 and 1, its id at 5.
 */
#ifndef VISU_GI_GATHER_GLSL
#define VISU_GI_GATHER_GLSL

#include "visu/gbuffer_id.glsl"

layout(std140, set = 0, binding = 0) uniform GatherParams {
    // xy the pixels that send rays, zw all pixels
    uvec4 u_size;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 5) uniform sampler2D gbuffer_id;

struct GatherPixel {
    vec3 at;
    vec3 n;
    float dist;
    bool lit;
};

ivec2 gather_full(ivec2 p)
{
    return min(p * 2, ivec2(u_size.zw) - 1);
}

GatherPixel gather_read(ivec2 full)
{
    GatherPixel g;
    vec4 position = texelFetch(gbuffer_position, full, 0);
    g.dist = length(position.xyz);
    g.lit = position.a >= 0.5 && g.dist < gi_sky_look.z;
    g.at = position.xyz + gi_eye.xyz;
    vec3 n = texelFetch(gbuffer_normal, full, 0).xyz;
    g.n = dot(n, n) > 1e-6 ? normalize(n) : vec3(0.0, 1.0, 0.0);
    return g;
}

vec3 gather_way(ivec2 p, vec3 n)
{
    // each pixel walks the same even sequence from a place of its own
    vec2 u = fract(gi_random(uvec3(p, 5u)).xy + fract(gi_noise.x * vec2(0.7548777, 0.5698403)));
    return gi_scatter(n, u);
}

vec3 gather_from(ivec2 p, GatherPixel g, vec3 way)
{
    vec3 from = g.at + g.n * (0.02 + g.dist * 0.0015);
    // a leaf stands among its like, and in the solid that stands in for them all: some way out of it
    if (gbuffer_id_decode(texelFetch(gbuffer_id, gather_full(p), 0).r) == GBUFFER_ID_FOLIAGE) {
        from += way * (0.04 + 0.2 * gi_random(uvec3(p, uint(gi_noise.x) + 21u)).x);
    }
    return from;
}

#endif
