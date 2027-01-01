/**
 * Where a rigid model stands in the thing it is a part of, so copies of one model need not look
 * alike. Mirrors visu::graphics::SurfaceFrame.words(): x and z in 1/256 m (16 bits each), then y
 * the same way, the turn in 1/256 of a circle and the seed (8 bits each). Two zero words are the
 * model's own frame and no crop.
 */
#ifndef VISU_SURFACE_GLSL
#define VISU_SURFACE_GLSL

// two 16-bit two's complement halves in 1/256 m
vec2 surface_metres(uint w)
{
    return vec2(ivec2(int(w << 16u) >> 16, int(w) >> 16)) / 256.0;
}

uint surface_seed(uint high)
{
    return high >> 24u;
}

// the model-space point `p` in the whole's frame
vec3 surface_point(uint low, uint high, vec3 p)
{
    float a = float((high >> 16u) & 0xFFu) * (6.28318530718 / 256.0);
    float c = cos(a);
    float s = sin(a);
    vec2 xz = surface_metres(low);
    float y = surface_metres(high & 0xFFFFu).x;
    return vec3(xz.x + c * p.x + s * p.z, y + p.y, xz.y - s * p.x + c * p.z);
}

// where on its texture a copy is cut from, in tiles: the R2 sequence, so few seeds lie far apart
vec2 surface_crop(uint seed)
{
    return fract(float(seed) * vec2(0.7548776662, 0.5698402910));
}

float surface_hash(ivec3 p)
{
    uint h = uint(p.x) * 0x8DA6B343u ^ uint(p.y) * 0xD8163841u ^ uint(p.z) * 0xCB1AB31Fu;
    h ^= h >> 15u;
    h *= 0x2C1B3C6Du;
    h ^= h >> 13u;
    return float(h & 0xFFFFu) / 65535.0;
}

float surface_noise(vec3 p)
{
    vec3 f = floor(p);
    ivec3 i = ivec3(f);
    vec3 t = p - f;
    t = t * t * (3.0 - 2.0 * t);
    vec4 near = vec4(surface_hash(i), surface_hash(i + ivec3(1, 0, 0)), surface_hash(i + ivec3(0, 1, 0)), surface_hash(i + ivec3(1, 1, 0)));
    vec4 far = vec4(surface_hash(i + ivec3(0, 0, 1)), surface_hash(i + ivec3(1, 0, 1)), surface_hash(i + ivec3(0, 1, 1)), surface_hash(i + ivec3(1, 1, 1)));
    vec4 z = mix(near, far, t.z);
    vec2 y = mix(z.xy, z.zw, t.y);
    return mix(y.x, y.y, t.x);
}

// slow tone over the whole, -1..1: `p` in units of the breakup's size
float surface_breakup(vec3 p)
{
    return (surface_noise(p) * 2.0 + surface_noise(p * 2.7 + 17.0)) * (2.0 / 3.0) - 1.0;
}

#endif
