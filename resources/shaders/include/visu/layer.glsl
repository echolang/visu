/**
 * Clothes worn over each other lie millimetres apart, and a coarse level's triangles cut through
 * what they lie on. A skin says in the length of a vertex' tangent how many layers over the bare
 * skin it lies (1 is none), and is drawn that much nearer to the eye, along the line of sight: only
 * its depth moves, so neither its outline nor its light does. What faces away from the eye (a
 * lining, the far side of a cuff) stays where it is. Under 1 it is drawn farther from the eye instead:
 * an eyeball, whose lids then cover it however a face, a look or a blink brings the two together.
 */
#ifndef VISU_LAYER_GLSL
#define VISU_LAYER_GLSL

// metres a layer at arm's length, and what each metre of distance adds as the levels get coarser
#define LAYER_NEAR 0.002
#define LAYER_FAR 0.0012
#define LAYER_MOST 0.014

vec3 layer_lift(vec3 world, vec3 normal, float along)
{
    float layers = abs(along) - 1.0;
    vec3 to_eye = u_camera_position.xyz - world;
    float away = length(to_eye);
    if (layers <= 0.0) {
        return world + to_eye * (layers * LAYER_NEAR / max(away, 1e-4));
    }
    vec3 way = to_eye / max(away, 1e-4);
    float open = smoothstep(-0.25, 0.05, dot(normal, way));
    float step_ = min(LAYER_NEAR + LAYER_FAR * max(away - 1.0, 0.0), LAYER_MOST);
    return world + way * min(layers * step_ * open, away * 0.1);
}

// the same for a place counted from the eye that is seen whichever way it faces
vec3 layer_lift_seen(vec3 seen, float along)
{
    float layers = abs(along) - 1.0;
    float away = length(seen);
    float step_ = layers <= 0.0 ? LAYER_NEAR : min(LAYER_NEAR + LAYER_FAR * max(away - 1.0, 0.0), LAYER_MOST);
    return seen - seen / max(away, 1e-4) * min(layers * step_, away * 0.1);
}

#endif
