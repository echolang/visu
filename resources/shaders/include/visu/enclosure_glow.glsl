/**
 * The light that bounces inside a building (visu::graphics::EnclosureGlow), per probe of its
 * enclosure: the cosine-weighted mean radiance that arrives on a face along +x +y +z -x -y -z, one
 * shared-exponent word a face. A diffuse surface gives back its albedo times it.
 */
#ifndef VISU_ENCLOSURE_GLOW_GLSL
#define VISU_ENCLOSURE_GLOW_GLSL

const uint ENCLOSURE_FACES = 6u;

uint glow_pack(vec3 c)
{
    c = clamp(c, vec3(0.0), vec3(65408.0));
    float peak = max(c.r, max(c.g, c.b));
    if (peak < 1.0e-6) {
        return 0u;
    }
    int e = clamp(int(floor(log2(peak))) + 1, -15, 16);
    float scale = exp2(float(9 - e));
    // a peak that rounds up to 512 belongs to the next exponent
    if (uint(peak * scale + 0.5) > 511u) {
        e += 1;
        scale *= 0.5;
    }
    uvec3 m = min(uvec3(c * scale + 0.5), uvec3(511u));
    return m.r | (m.g << 9u) | (m.b << 18u) | (uint(e + 15) << 27u);
}

vec3 glow_unpack(uint w)
{
    float scale = exp2(float(int(w >> 27u) - 24));
    return vec3(float(w & 511u), float((w >> 9u) & 511u), float((w >> 18u) & 511u)) * scale;
}

#endif
