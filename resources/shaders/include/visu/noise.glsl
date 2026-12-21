/**
 * Per-pixel noise a frame counter walks.
 */
#ifndef VISU_NOISE_GLSL
#define VISU_NOISE_GLSL

// interleaved gradient noise (Jimenez 2014), 0..1 at pixel `p`
float interleaved_gradient_noise(vec2 p)
{
    return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715))));
}

#endif
