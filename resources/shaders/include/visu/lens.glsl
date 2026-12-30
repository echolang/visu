/**
 * How near the camera's lens brings a thing: visu::graphics::LensView, the same rule. Change both.
 *
 * `along`: xyz where the camera looks, w what a metre counts in the middle of the picture, 1 through a
 * usual lens. `rim`: x, y the tangents off the middle between which that fades back to 1.
 */
#ifndef VISU_LENS_GLSL
#define VISU_LENS_GLSL

// what a metre to the box counts. `slack` widens its ball: with 2 the answer for a box is never more
// than for any box inside it
float lens_at(vec4 along, vec4 rim, vec3 eye, vec3 lo, vec3 hi, float slack)
{
    if (along.w >= 1.0) {
        return 1.0;
    }

    vec3 to = (lo + hi) * 0.5 - eye;
    float radius = length(hi - lo) * 0.5 * slack;
    float ahead = dot(to, along.xyz);
    float aside = max(length(to - along.xyz * ahead) - radius, 0.0);
    float reach = ahead + radius;
    if (reach <= 0.0) {
        return 1.0;
    }
    return mix(along.w, 1.0, smoothstep(rim.x, rim.y, aside / reach));
}

#endif
