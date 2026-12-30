/**
 * What the passes of visu::graphics::LampRays hand each other besides the shares.
 */
#ifndef VISU_LAMP_HISTORY_GLSL
#define VISU_LAMP_HISTORY_GLSL

// what a ray speaks of: the light of a surface and its highlight, or one of them
const float LAMP_BOTH = 8.0;
const float LAMP_LIGHT = 16.0;
const float LAMP_GLEAM = 24.0;

// in place of the frames: a share that is not to be filtered
const float LAMP_FINAL = -1.0;

// the most frames `lamp_keep` holds: a half float is exact up to 2048
const float LAMP_FRAMES_MOST = 63.0;

// the frames a share stands on and the width of its penumbra (metres, 0 lit) in one half float. The
// width goes in steps of a half stop, rounded by `dither` so that a slow change still gets through
float lamp_keep(float frames, float width, float dither)
{
    float code = width > 0.0 ? clamp(floor(2.0 * log2(width) + 21.0 + dither), 1.0, 31.0) : 0.0;
    return clamp(frames, 0.0, LAMP_FRAMES_MOST) * 32.0 + code;
}

float lamp_frames(float kept)
{
    return floor(kept / 32.0);
}

float lamp_width(float kept)
{
    float code = kept - floor(kept / 32.0) * 32.0;
    return code > 0.5 ? exp2((code - 21.0) * 0.5) : 0.0;
}

#endif
