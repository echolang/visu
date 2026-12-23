/**
 * The grain of a surface looked at from a hand's breadth: the material's detail map laid through the
 * world from three sides, so it is the same size on every rock, however large the rock was set down
 * and however its own texture is cut up. It moves over a thing that moves: for what stands still.
 * The includer includes visu/bindless.glsl and visu/material_table.glsl.
 */
#ifndef VISU_GRAIN_GLSL
#define VISU_GRAIN_GLSL

// metres from the eye it starts to go at, and is gone
const vec2 GRAIN_FADE = vec2(10.0, 25.0);
// the second reading is this many times smaller, so it holds what the first is too smooth for
const float GRAIN_FINER = 4.3;
// a side that faces away more than this is not read
const float GRAIN_LEAST = 0.04;
// how far it tilts the normal and how much it darkens, both readings together
const float GRAIN_TILT = 0.75;
const float GRAIN_TONE = 1.1;

vec3 grain_read(uint map, vec2 uv, vec2 dx, vec2 dy)
{
    // far from the origin a tile count has no bits left for the texel, so only its fraction goes in
    vec3 broad = table_sample_grad(map, MODEL_TABLE_SAMPLER, fract(uv), dx, dy).rgb;
    vec3 fine = table_sample_grad(map, MODEL_TABLE_SAMPLER, fract(uv * GRAIN_FINER + 0.37), dx * GRAIN_FINER, dy * GRAIN_FINER).rgb;
    return broad + fine - 1.0;
}

// `world` where the fragment stands with its derivatives, `face` the way the mesh faces there,
// `metres` one tile's side. rgb: the tilt to add to the normal; a: what to multiply the albedo by
vec4 surface_grain(uint map, vec3 world, vec3 dx, vec3 dy, vec3 face, float metres, float amount)
{
    vec3 w = face * face;
    w *= w;
    w /= w.x + w.y + w.z;
    w = max(w - GRAIN_LEAST, 0.0);
    w /= w.x + w.y + w.z;
    float k = 1.0 / metres;
    vec3 p = world * k;
    vec3 px = dx * k;
    vec3 py = dy * k;
    vec4 sum = vec4(0.0);
    // image up is the axis named second
    if (w.x > 0.0) {
        vec3 g = grain_read(map, vec2(p.z, -p.y), vec2(px.z, -px.y), vec2(py.z, -py.y));
        sum += w.x * vec4(0.0, g.y, g.x, g.z);
    }
    if (w.y > 0.0) {
        vec3 g = grain_read(map, vec2(p.x, -p.z), vec2(px.x, -px.z), vec2(py.x, -py.z));
        sum += w.y * vec4(g.x, 0.0, g.y, g.z);
    }
    if (w.z > 0.0) {
        vec3 g = grain_read(map, vec2(p.x, -p.y), vec2(px.x, -px.y), vec2(py.x, -py.y));
        sum += w.z * vec4(g.x, g.y, 0.0, g.z);
    }
    return vec4(sum.xyz * (2.0 * GRAIN_TILT * amount), max(1.0 + sum.w * 2.0 * GRAIN_TONE * amount, 0.0));
}

#endif
