/**
 * What light a traced ray brings home: the sky where it met nothing, else what the key light and
 * the lamps put on the surface it met, each behind a shadow ray of its own. Mirrors
 * visu::graphics::GiFrame, and binds what visu::graphics::GiWorldData.bind binds: uniform 1, storage
 * 0 and 1, textures 11 to 14; with GI_PROBES also storage 9 and textures 9 and 10.
 *
 * Light here is what the light pass multiplies by an albedo: irradiance over pi. So a surface gives
 * back `albedo * (key and lamps / pi + the light of its surroundings)`.
 *
 * GI_CULL and GI_MASK say what the rays see: solid geometry and the stand-ins of leaves as declared
 * here, the alpha tested leaves themselves with GI_LEAVES.
 */
#ifndef VISU_GI_WORLD_GLSL
#define VISU_GI_WORLD_GLSL

#define RAY_GROUND_SLOT 13

#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#include "visu/ray.glsl"
#include "visu/ray_surface.glsl"
#include "visu/light_gpu.glsl"
#include "visu/cloud_shade.glsl"

#ifdef GI_LEAVES
#define GI_CULL 0u
#define GI_MASK (RAY_MASK_OPAQUE | RAY_MASK_CUTOUT)
#else
#define GI_CULL gl_RayFlagsCullNoOpaqueEXT
#define GI_MASK (RAY_MASK_OPAQUE | RAY_MASK_SOLID)
#endif

// how wide a diffuse ray's cone is a metre along it, for the alpha tests
#define GI_SPREAD 0.05
#define GI_PI 3.14159265
// metres before a lamp's ball at which a ray to it ends (visu::graphics::LampRays.clear)
#define GI_LAMP_CLEAR 0.03

layout(std140, set = 0, binding = 1) uniform GiFrame {
    // xyz the eye, w seconds for the flicker
    vec4 gi_eye;
    // xyz toward the key light, w 1 while there is one
    vec4 gi_key;
    // rgb what it puts on a surface that faces it
    vec4 gi_key_light;
    // rgb the night sky from above, w the share of it from below
    vec4 gi_night;
    // x blend toward the second sky, y the mip a ray reads, z metres traced round the eye, w metres
    // over which that fades out
    vec4 gi_sky_look;
    // the ground's colours: xy the map's low corner, z one over its side, w 0 without one
    vec4 gi_ground;
    vec4 gi_cloud_place;
    vec4 gi_cloud_light;
    // xyz the low corner of the lamp grid, w metres a cell
    vec4 gi_grid;
    // xyz its cells, w lamps in reach (0: none, and no list is read)
    vec4 gi_grid_size;
    // x frames so far, yz this frame's noise offsets, w how much of a hurry the light is in
    // (visu::graphics::LightHurry)
    vec4 gi_noise;
    // each box of probes: xyz the low cell of its corner, w metres between two of them
    vec4 gi_cascades[6];
};

layout(set = 1, binding = 11) uniform samplerCube gi_sky_a;
layout(set = 1, binding = 12) uniform samplerCube gi_sky_b;
layout(set = 1, binding = 14) uniform sampler2D gi_clouds;

layout(std430, set = 2, binding = 0) readonly buffer GiLights {
    LightGpu gi_lights[];
};

// GI_CELL_WORDS a cell: how many lamps, then their slots, the strongest first come
layout(std430, set = 2, binding = 1) readonly buffer GiLightCells {
    uint gi_light_cells[];
};

#define GI_CELL_WORDS 16u

// the sky along `d`, the ground of its lower half included
vec3 gi_sky(vec3 d)
{
    vec3 day = textureLod(gi_sky_a, d, gi_sky_look.y).rgb;
    if (gi_sky_look.x > 0.0) {
        day = mix(day, textureLod(gi_sky_b, d, gi_sky_look.y).rgb, gi_sky_look.x);
    }
    // the light pass knows the night as light from a whole half space, a straight line in the
    // normal's height; this is the sky that adds up to it
    float up = 0.5 + 0.5 * gi_night.w;
    float tilt = 0.5 - 0.5 * gi_night.w;
    // no brighter than what the irradiance maps were made of
    return min(day, vec3(8.0)) + gi_night.rgb * (up + 1.5 * tilt * d.y);
}

// how much of a light from `toward` a surface takes: a leaf also from behind
float gi_facing(RaySurface s, vec3 toward)
{
    float c = dot(s.normal, toward);
    return s.leaf ? max(c, 0.0) * 0.7 + max(-c, 0.0) * 0.3 : max(c, 0.0);
}

bool gi_shut(vec3 from, vec3 toward, float far)
{
    if (ray_blocked(from, toward, 0.001, far, GI_MASK, GI_CULL, GI_SPREAD)) {
        return true;
    }
    return ray_height_hit(from, toward, 1.5 * ray_height_cell(), far) >= 0.0;
}

// the key light on `s`, over pi
vec3 gi_key_on(RaySurface s, vec3 from)
{
    float facing = gi_key.w > 0.0 ? gi_facing(s, gi_key.xyz) : 0.0;
    if (facing <= 0.0) {
        return vec3(0.0);
    }
    float share = cloud_shade(gi_clouds, gi_cloud_place, gi_cloud_light, s.at);
    if (share <= 0.0 || gi_shut(from, gi_key.xyz, 4000.0)) {
        return vec3(0.0);
    }
    return gi_key_light.rgb * (facing * share / GI_PI);
}

// what lamp `l` would put on `s` with nothing between, over pi
vec3 gi_lamp_on(RaySurface s, LightGpu l, out vec3 toward, out float dist)
{
    vec3 to = l.position_radius.xyz - s.at;
    dist = length(to);
    toward = to / max(dist, 1e-4);
    if (dist >= l.position_radius.w) {
        return vec3(0.0);
    }
    return light_radiance(l, dist, gi_eye.w) * (light_cone(l, -toward) * gi_facing(s, toward) / GI_PI);
}

// three words into three random numbers (Jarzynski and Olano, pcg3d)
uvec3 gi_hash(uvec3 v)
{
    v = v * 1664525u + 1013904223u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    v ^= v >> 16u;
    v.x += v.y * v.z;
    v.y += v.z * v.x;
    v.z += v.x * v.y;
    return v;
}

vec3 gi_random(uvec3 v)
{
    return vec3(gi_hash(v) >> 8u) / 16777216.0;
}

// whether something stands between `from` and a random point of lamp `l`: its ball as it is seen
// from there, and no farther than its surface, as the rays of gpu/lamp_trace.comp go
bool gi_lamp_shut(vec3 from, LightGpu l, vec2 u)
{
    vec3 toward = l.position_radius.xyz - from;
    float dist = max(length(toward), 1e-4);
    toward /= dist;
    float radius = l.source.w;
    float r = sqrt(u.x) * radius;
    float phi = 6.2831853 * u.y;
    vec3 side = abs(toward.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 t = normalize(cross(side, toward));
    vec3 way = toward * dist + (t * cos(phi) + cross(toward, t) * sin(phi)) * r;
    float far = length(way);
    return gi_shut(from, way / far, max(far - sqrt(max(radius * radius - r * r, 0.0)) - GI_LAMP_CLEAR, 0.002));
}

// one lamp of those that reach `s`, picked by what each would give, for all of them
vec3 gi_lamps_on(RaySurface s, vec3 from, float pick)
{
    if (gi_grid_size.w < 0.5) {
        return vec3(0.0);
    }
    ivec3 c = ivec3(floor((s.at - gi_grid.xyz) / gi_grid.w));
    ivec3 size = ivec3(gi_grid_size.xyz);
    if (any(lessThan(c, ivec3(0))) || any(greaterThanEqual(c, size))) {
        return vec3(0.0);
    }
    uint word = uint((c.z * size.y + c.y) * size.x + c.x) * GI_CELL_WORDS;
    uint count = min(gi_light_cells[word], GI_CELL_WORDS - 1u);
    float total = 0.0;
    vec3 chosen = vec3(0.0);
    uint lamp = 0u;
    float weight = 0.0;
    for (uint i = 0u; i < count; i++) {
        vec3 toward;
        float dist;
        uint slot = gi_light_cells[word + 1u + i];
        vec3 light = gi_lamp_on(s, gi_lights[slot], toward, dist);
        float w = dot(light, vec3(0.2126, 0.7152, 0.0722));
        if (w <= 0.0) {
            continue;
        }
        total += w;
        // keeps each with the chance of its share, on one random number
        float keep = w / total;
        if (pick < keep) {
            pick /= keep;
            chosen = light;
            lamp = slot;
            weight = w;
        } else {
            pick = (pick - keep) / max(1.0 - keep, 1e-6);
        }
    }
    if (weight <= 0.0) {
        return vec3(0.0);
    }
    vec3 u = gi_random(floatBitsToUint(vec3(pick, s.at.xz)));
    if (gi_lamp_shut(from, gi_lights[lamp], u.xy)) {
        return vec3(0.0);
    }
    return chosen * (total / weight);
}

// a point just off `s`, for the rays that leave it
vec3 gi_off(RaySurface s)
{
    return s.at + s.normal * (0.01 + 0.0005 * s.t);
}

vec3 gi_direct(RaySurface s, float pick)
{
    vec3 from = gi_off(s);
    return gi_key_on(s, from) + gi_lamps_on(s, from, pick);
}

RaySurface gi_trace(vec3 from, vec3 dir, float far)
{
    return ray_surface(from, dir, far, 1.5 * ray_height_cell(), GI_MASK, GI_CULL, GI_SPREAD, gi_ground);
}

// the same from a point in the air, which has no ground of its own to get clear of
RaySurface gi_trace_near(vec3 from, vec3 dir, float far)
{
    return ray_surface(from, dir, far, 0.0, GI_MASK, GI_CULL, GI_SPREAD, gi_ground);
}

// a direction off `n`, as light falls on it: the more the straighter
vec3 gi_scatter(vec3 n, vec2 u)
{
    float r = sqrt(u.x);
    float phi = 6.2831853 * u.y;
    vec3 side = abs(n.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
    vec3 t = normalize(cross(side, n));
    vec3 b = cross(n, t);
    return normalize(t * (cos(phi) * r) + b * (sin(phi) * r) + n * sqrt(max(1.0 - u.x, 1e-4)));
}

#ifdef GI_PROBES
#include "visu/gi_probe.glsl"
#endif

// how much of the traced light counts `dist` metres from the eye
float gi_share(float dist)
{
    return 1.0 - smoothstep(gi_sky_look.z - gi_sky_look.w, gi_sky_look.z, dist);
}

#endif
