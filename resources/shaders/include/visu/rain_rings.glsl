/**
 * The rings of rain on water: how its surface leans, for puddles and lakes alike.
 */
#ifndef VISU_RAIN_RINGS_GLSL
#define VISU_RAIN_RINGS_GLSL

vec3 rings_hash(ivec2 cell, int turn)
{
    uvec3 v = uvec3(cell.x, cell.y, turn) * uvec3(1597334673u, 3812015801u, 2798796415u);
    uint n = (v.x ^ v.y ^ v.z) * 1597334673u;
    n ^= n >> 15u;
    n *= 2246822519u;
    n ^= n >> 13u;
    return vec3(n & 1023u, (n >> 10u) & 1023u, (n >> 20u) & 1023u) / 1023.0;
}

vec2 rings_layer(vec2 at, float seconds, float hard, float cells)
{
    vec2 p = at * cells;
    ivec2 cell = ivec2(floor(p));
    vec2 slope = vec2(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            ivec2 c = cell + ivec2(x, y);
            float own = rings_hash(c, 0).x;
            float turn = seconds * 1.7 + own * 7.0;
            vec3 h = rings_hash(c, int(floor(turn)));
            if (h.z > hard) {
                continue;
            }
            float age = fract(turn);
            vec2 off = p - (vec2(c) + 0.15 + 0.7 * h.xy);
            float far = length(off);
            float front = far - age * 0.95;
            float wave = sin(front * 42.0) * exp(-front * front * 90.0) * (1.0 - age) * (1.0 - age);
            slope += off / max(far, 0.02) * wave;
        }
    }
    return slope;
}

// the slope along x and z at world `xz`, `hard` 0 to 1; gone where a pixel is `wide` metres
vec2 rain_rings(vec2 xz, float seconds, float hard, float wide)
{
    float seen = 1.0 - smoothstep(0.008, 0.035, wide);
    if (hard <= 0.0 || seen <= 0.0) {
        return vec2(0.0);
    }
    return (rings_layer(xz, seconds, hard, 4.3) + rings_layer(xz + 13.7, seconds + 3.1, hard, 6.1) * 0.7) * seen;
}

#endif
