/**
 * Light through leaves (visu::graphics::LeafLight). A leaf passes on part of what falls on its back,
 * and a crown is many leaves deep: the rim of a tree against the sun glows, its middle stays dark.
 * How thin a material's leaves are and how open a leaf lies in its crown share the finish byte of the
 * GBuffer, which a leaf has no other use for (3 bits and 5).
 */
#ifndef VISU_LEAF_GLSL
#define VISU_LEAF_GLSL

#include "visu/constants.glsl"

// what the pigment leaves of light that went all the way through: warmer than the lit face, no blue
const vec3 LEAF_TINT = vec3(1.30, 1.30, 0.45);
// how fast a crown swallows light, over its thickest way
const float LEAF_DENSE = 1.7;
// what goes through evenly, and what goes on toward an eye that looks into the light
const float LEAF_EVEN = 0.45;
const float LEAF_GLARE = 2.6;
// of the light through, what is left on the side the sun is on: there it is part of the lit face
const float LEAF_FRONT = 0.10;
// what a leaf in another leaf's shade still gets of it
const float LEAF_SHADED = 0.40;

float leaf_pack(float thin, float open)
{
    float a = floor(clamp(thin, 0.0, 1.0) * 7.0 + 0.5);
    float b = floor(clamp(open, 0.0, 1.0) * 31.0 + 0.5);
    return (a * 32.0 + b) / 255.0;
}

// x how much light a leaf lets through, y how open it lies: 1 in the skin of its crown
vec2 leaf_unpack(float packed)
{
    float code = floor(packed * 255.0 + 0.5);
    float a = floor(code / 32.0);
    return vec2(a / 7.0, (code - a * 32.0) / 31.0);
}

/**
 * The light through a leaf toward the eye, per unit of light. `N` is the crown's normal, so how far
 * it turns from the light says how much crown lies in between. `vis` is what reaches this leaf and
 * `beyond` what reaches its crown at all.
 */
vec3 leaf_through(vec3 N, vec3 V, vec3 L, vec3 albedo, vec2 leaf, float vis, float beyond)
{
    float NdotL = dot(N, L);
    float deep = exp(-LEAF_DENSE * max(-NdotL, 0.0)) * mix(0.40, 1.0, leaf.y);
    float toward = clamp(-dot(V, L), 0.0, 1.0);
    toward *= toward;
    float lobe = LEAF_EVEN + LEAF_GLARE * toward * toward;
    float back = mix(1.0, LEAF_FRONT, smoothstep(-0.15, 0.55, NdotL));
    // 0.5 is the common leaf
    return albedo * LEAF_TINT * (2.0 * leaf.x * lobe * deep * back * beyond * mix(LEAF_SHADED, 1.0, vis) / PI);
}

/**
 * How much of the lit leaves round it a leaf sees: more on the sun's side, on top and beside leaves
 * that are lit themselves, less in the heart of the crown.
 */
float leaf_fill(vec3 N, vec3 L, float open, float vis)
{
    return mix(0.55, 1.45, 0.5 + 0.5 * dot(N, L)) * mix(0.70, 1.15, N.y * 0.5 + 0.5) * mix(0.50, 1.05, vis) * mix(0.45, 1.10, open);
}

// how fast a pictured crown swallows the light on its way in, over the radius of its ball
const float LEAF_PICTURED = 0.35;

/**
 * How far it is out of a pictured crown toward the light, in radii of its ball: from a leaf that lies
 * `open` in it (`leaf_unpack`) on the side `N` turns to.
 */
float leaf_way_out(vec3 N, vec3 L, float open)
{
    float in_ball = 0.10 + 0.80 * open;
    float along = in_ball * dot(N, L);
    return sqrt(max(1.0 - in_ball * in_ball + along * along, 0.0)) - along;
}

// how much of the sky gets to a leaf past the rest of its crown
float leaf_sky(vec3 N, float open)
{
    return mix(0.75, 1.10, N.y * 0.5 + 0.5) * mix(0.18, 1.05, open);
}

#endif
