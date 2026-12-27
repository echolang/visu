/**
 * What the sun or the moon and the lamps put on a surface inside a building, found by walking its
 * voxels, and the uniform that names them (visu::graphics::EnclosureBounceParams). Include after
 * visu/constants.glsl and visu/enclosure.glsl.
 */
#ifndef VISU_ENCLOSURE_DIRECT_GLSL
#define VISU_ENCLOSURE_DIRECT_GLSL

#define GLOW_LAMPS 24

layout(std140, set = 0, binding = 0) uniform EnclosureBounceParams {
    // xyz the first probe of the region, w the volume's slot
    ivec4 u_first;
    // xyz the region in probes, w the first probe of this batch
    ivec4 u_region;
    // x probes in this batch, y the sweep, z sweeps in all, w rays a sweep
    ivec4 u_batch;
    // xyz a voxel in metres, w lamps
    vec4 u_voxel;
    // xyz toward the key light in the building's frame, w 1 when the lamps' part of the last solve still
    // holds (gpu/enclosure_bounce.comp)
    vec4 u_key;
    // rgb its light
    vec4 u_key_light;
    // xyz the lamp in voxels, w its reach in metres; then rgb its light
    vec4 u_lamps[GLOW_LAMPS * 2];
};

// walk the voxels from `from` along `d` to `end` (in lengths of d): whether something solid
// stops it, and then where, on which face, and the open cell before it
bool march(vec3 from, ivec3 cell, vec3 d, float end, out float t, out vec3 n, out ivec3 open)
{
    uint slot = uint(u_first.w);
    ivec3 lo = u_first.xyz * ENCLOSURE_STEP;
    ivec3 hi = (u_first.xyz + u_region.xyz) * ENCLOSURE_STEP;
    ivec3 dir = ivec3(sign(d));
    vec3 inv = 1.0 / max(abs(d), vec3(1e-5));
    vec3 next = mix(vec3(cell + 1) - from, from - vec3(cell), lessThan(d, vec3(0.0))) * inv;
    t = 0.0;
    n = vec3(0.0);
    open = cell;
    for (int i = 0; i < 400; i++) {
        open = cell;
        if (next.x <= next.y && next.x <= next.z) {
            t = next.x;
            n = vec3(-dir.x, 0, 0);
            cell.x += dir.x;
            next.x += inv.x;
        } else if (next.y <= next.z) {
            t = next.y;
            n = vec3(0, -dir.y, 0);
            cell.y += dir.y;
            next.y += inv.y;
        } else {
            t = next.z;
            n = vec3(0, 0, -dir.z);
            cell.z += dir.z;
            next.z += inv.z;
        }
        if (t >= end || any(lessThan(cell, lo)) || any(greaterThanEqual(cell, hi))) {
            return false;
        }
        if (enclosure_solid(cell, slot)) {
            return true;
        }
        // a paved floor lies in the ground's top layer; bare ground gives nothing back
        if (cell.y < ENCLOSURE_GROUND) {
            return false;
        }
    }
    return false;
}

bool reaches(vec3 from, ivec3 cell, vec3 d, float end)
{
    float t;
    vec3 n;
    ivec3 open;
    return !march(from, cell, d, end, t, n, open);
}

// what the sun or the moon puts on the wall at `at`, times PI
vec3 direct_key(vec3 at, vec3 n, ivec3 open)
{
    // a hair off the wall: the walk starts in the open cell before it
    vec3 from = at + n * 0.01;
    float facing = dot(n, u_key.xyz);
    if (facing > 0.0 && u_key_light.g + u_key_light.r > 0.0 && reaches(from, open, u_key.xyz / u_voxel.xyz, 1.0e6)) {
        return u_key_light.rgb * facing;
    }
    return vec3(0.0);
}

// what the lamps put there, times PI
vec3 direct_lamps(vec3 at, vec3 n, ivec3 open)
{
    vec3 sum = vec3(0.0);
    vec3 from = at + n * 0.01;
    for (int i = 0; i < int(u_voxel.w); i++) {
        vec4 lamp = u_lamps[i * 2];
        vec3 d = lamp.xyz - from;
        vec3 metres = d * u_voxel.xyz;
        float dist = length(metres);
        float cosine = dot(n, metres) / max(dist, 1e-4);
        if (dist >= lamp.w || cosine <= 0.0) {
            continue;
        }
        // the lamp's own body is solid too: the last voxel and a half do not count
        float end = 1.0 - 1.5 / max(length(d), 1.5);
        if (end > 0.0 && !reaches(from, open, d, end)) {
            continue;
        }
        float x = dist / lamp.w;
        float window = clamp(1.0 - x * x * x * x, 0.0, 1.0);
        sum += u_lamps[i * 2 + 1].rgb * (cosine * window * window / (dist * dist + 1.0));
    }
    return sum;
}

// both, over PI
vec3 direct(vec3 at, vec3 n, ivec3 open)
{
    return (direct_key(at, n, open) + direct_lamps(at, n, open)) / PI;
}

#endif
