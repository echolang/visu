/**
 * The light of a closed cloud layer (visu::graphics::SkyVeil): `deck` its mean radiance from below in
 * rgb, how far it is closed in w. Shared by what fills the sky's tables and light cubes.
 */
#ifndef VISU_OVERCAST_GLSL
#define VISU_OVERCAST_GLSL

/**
 * Its radiance along `dir`: three times as bright overhead as at the horizon, as measured under real
 * ones, over land that sends a little of it back. `soft` widens the step between the two.
 */
vec3 overcast(vec3 dir, vec3 deck, float soft)
{
    // the mean over the half sphere, weighted as a level surface takes it, is 1
    float up = (1.0 + 2.0 * max(dir.y, 0.0)) * (3.0 / 7.0);
    vec3 land = deck * vec3(0.17, 0.16, 0.12);
    return mix(land, deck * up, smoothstep(-soft, soft, dir.y));
}

#endif
