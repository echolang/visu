/**
 * Which of two levels of a model a pixel shows while one fades into the other
 * (visu/scene_lod.glsl): the new one where a fixed noise lies under how far it has come, the old
 * one everywhere else, so the two never leave a pixel out and never both claim one. While TAA
 * runs, the noise walks through its eight jitter places in even steps and the history mixes them.
 * Needs visu/camera.glsl
 */
#ifndef VISU_DISSOLVE_GLSL
#define VISU_DISSOLVE_GLSL

bool dissolve_drops(uint tag, vec2 pixel)
{
    if ((tag & SCENE_FADE_ON) == 0u) {
        return false;
    }

    float noise = fract(52.9829189 * fract(dot(floor(pixel), vec2(0.06711056, 0.00583715))));
    // the jitter's x in pixels: the first eight of the base 2 Halton row, an eighth apart
    noise = fract(noise + u_jitter.x * u_resolution.x * 0.5);
    bool fresh = noise * 255.0 < float(tag & 0xFFu);
    return fresh != ((tag & SCENE_FADE_NEW) != 0u);
}

#endif
