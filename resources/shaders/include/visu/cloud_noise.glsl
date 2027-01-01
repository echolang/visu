/**
 * Noise that repeats, for the cloud tables. Every function takes a point in cells and the number
 * of cells it repeats after, wraps the lattice by it and hashes with integers, so a table filled
 * over exactly that many cells joins its own other side, and every GPU fills it the same.
 */
#ifndef VISU_CLOUD_NOISE_GLSL
#define VISU_CLOUD_NOISE_GLSL

// Jarzynski and Olano's pcg3d
uvec3 cloud_hash(uvec3 v)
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

// three values in 0..1 for the lattice point `cell`, the same every `period` cells
vec3 cloud_cell(ivec3 cell, int period, uint seed)
{
    ivec3 c = ((cell % period) + period) % period;
    return vec3(cloud_hash(uvec3(c) + seed * 101u) >> 8u) / 16777215.0;
}

/**
 * Gradient noise, about -1 to 1.
 */
float cloud_perlin(vec3 p, int period, uint seed)
{
    ivec3 i = ivec3(floor(p));
    vec3 f = fract(p);
    vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float n[8];
    for (int k = 0; k < 8; k++) {
        ivec3 o = ivec3(k & 1, (k >> 1) & 1, k >> 2);
        vec3 g = cloud_cell(i + o, period, seed) * 2.0 - 1.0;
        n[k] = dot(g, f - vec3(o));
    }
    vec4 x = mix(vec4(n[0], n[2], n[4], n[6]), vec4(n[1], n[3], n[5], n[7]), u.x);
    vec2 y = mix(x.xz, x.yw, u.y);
    return mix(y.x, y.y, u.z) * 1.5;
}

/**
 * One round lump a cell: 1 at its middle, falling to 0 a cell away.
 */
float cloud_worley(vec3 p, int period, uint seed)
{
    ivec3 i = ivec3(floor(p));
    vec3 f = fract(p);
    float nearest = 1.0;
    for (int z = -1; z <= 1; z++) {
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                ivec3 o = ivec3(x, y, z);
                vec3 d = vec3(o) + cloud_cell(i + o, period, seed) - f;
                nearest = min(nearest, dot(d, d));
            }
        }
    }
    return 1.0 - sqrt(nearest);
}

/**
 * Three octaves of lumps from `cells` a side.
 */
float cloud_lumps(vec3 uvw, int cells, uint seed)
{
    return cloud_worley(uvw * float(cells), cells, seed) * 0.625
        + cloud_worley(uvw * float(cells * 2), cells * 2, seed + 1u) * 0.25
        + cloud_worley(uvw * float(cells * 4), cells * 4, seed + 2u) * 0.125;
}

#endif
