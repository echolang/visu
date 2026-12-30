/**
 * How far off true a pane of glass is. The includer has included visu/surface.glsl.
 */
#ifndef VISU_PANE_WAVE_GLSL
#define VISU_PANE_WAVE_GLSL

#ifndef SKINNED
// old panes: each stands a little off true and none is quite flat
vec3 pane_wave(vec3 N, vec3 at, uint seed)
{
    const float e = 0.06;
    vec3 p = at * 1.7 + float(seed);
    float h = surface_noise(p);
    vec3 slope = vec3(surface_noise(p + vec3(e, 0.0, 0.0)), surface_noise(p + vec3(0.0, e, 0.0)), surface_noise(p + vec3(0.0, 0.0, e))) - h;
    vec3 lean = vec3(surface_crop(seed), fract(float(seed) * 0.4180339887)) - 0.5;
    return normalize(N + slope * (0.012 / e) + lean * 0.02);
}
#endif

#endif
