#ifndef VISU_GRADE_GLSL
#define VISU_GRADE_GLSL
#include "visu/noise.glsl"

/**
 * The colour grade's lookup table, 32 steps a colour in a strip of 32 blue slices side by side:
 * red along x, green down y (`GRADE_SIZE` in src/graphics/deferred/colorgrade.eco). Filled by
 * grade_lut.comp, read by tonemap.frag.
 */
const float GRADE_SIZE = 32.0;

/**
 * The display colour `c` through `table`: the hardware filters red and green, the two blue slices
 * are mixed here. The table must be sampled linear and clamped.
 */
vec3 grade_lookup(sampler2D table, vec3 c)
{
    vec3 at = clamp(c, 0.0, 1.0) * (GRADE_SIZE - 1.0);
    float low = floor(at.b);
    float high = min(low + 1.0, GRADE_SIZE - 1.0);
    float v = (at.g + 0.5) / GRADE_SIZE;
    float width = GRADE_SIZE * GRADE_SIZE;
    vec3 a = textureLod(table, vec2((low * GRADE_SIZE + at.r + 0.5) / width, v), 0.0).rgb;
    vec3 b = textureLod(table, vec2((high * GRADE_SIZE + at.r + 0.5) / width, v), 0.0).rgb;
    return mix(a, b, at.b - low);
}

/**
 * Half a display step either way in a fixed pattern, so a stretched
 * sky does not band in an 8-bit target. The same every frame.
 */
float grade_dither(vec2 pixel)
{
    return (interleaved_gradient_noise(pixel) - 0.5) / 255.0;
}

#endif
