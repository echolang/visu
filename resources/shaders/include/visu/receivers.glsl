/**
 * Whether anything the camera sees can stand in a thing's shadow (visu::graphics::ReceiverMask). For
 * each of the sun's first cascades a small picture from the light holds how deep the farthest point
 * lies that is looked up there, and a pyramid of it. A caster shades nothing in view when its whole
 * rectangle holds no such point, or none behind it.
 */
#ifndef VISU_RECEIVERS_GLSL
#define VISU_RECEIVERS_GLSL

#include "visu/screen.glsl"

// cascades that have a mask, its texels a side, levels
#define RECEIVER_CASCADES 2
#define RECEIVER_SIDE 64
#define RECEIVER_LEVELS 7

// where level `level` of a cascade starts: level 0 on the left, the others stacked on its right, a
// cascade below the other
ivec2 receiver_level_at(int cascade, int level)
{
    ivec2 at = ivec2(0, cascade * RECEIVER_SIDE);
    if (level > 0) {
        // 32 + 16 + .. of the levels before
        at += ivec2(RECEIVER_SIDE, RECEIVER_SIDE - (RECEIVER_SIDE >> (level - 1)));
    }
    return at;
}

#ifdef RECEIVERS
layout(std140, set = 0, binding = 2) uniform ReceiverParams {
    mat4 u_receiver_light[RECEIVER_CASCADES];
};

layout(set = 1, binding = 7) uniform sampler2D u_receivers;

bool receivers_miss(int cascade, vec3 lo, vec3 hi)
{
    mat4 m = u_receiver_light[cascade];
    // the light's projection is straight: the middle and what the half sides add to it
    vec3 c = (m * vec4((lo + hi) * 0.5, 1.0)).xyz;
    vec3 h = (hi - lo) * 0.5;
    vec3 e = abs(m[0].xyz) * h.x + abs(m[1].xyz) * h.y + abs(m[2].xyz) * h.z;
    vec2 from = uv_from_ndc(vec2(c.x - e.x, c.y + e.y)) * float(RECEIVER_SIDE);
    vec2 to = uv_from_ndc(vec2(c.x + e.x, c.y - e.y)) * float(RECEIVER_SIDE);
    vec2 most = vec2(float(RECEIVER_SIDE - 1));
    ivec2 a = ivec2(clamp(floor(from), vec2(0.0), most));
    ivec2 b = ivec2(clamp(floor(to), vec2(0.0), most));

    // the finest level where the rectangle meets 2 x 2 texels at most
    int level = 0;
    while (level < RECEIVER_LEVELS - 1 && any(greaterThan((b >> level) - (a >> level), ivec2(1)))) {
        level += 1;
    }
    ivec2 at = receiver_level_at(cascade, level);
    ivec2 p = a >> level;
    ivec2 q = b >> level;
    float far = max(
        max(texelFetch(u_receivers, at + p, 0).r, texelFetch(u_receivers, at + q, 0).r),
        max(texelFetch(u_receivers, at + ivec2(p.x, q.y), 0).r, texelFetch(u_receivers, at + ivec2(q.x, p.y), 0).r)
    );
    return far < 0.0 || c.z - e.z > far;
}
#endif

#endif
