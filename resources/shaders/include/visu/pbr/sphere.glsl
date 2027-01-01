#ifndef PBR_SPHERE_GLSL
#define PBR_SPHERE_GLSL

/**
 * Specular direction for a spherical source: the representative point on the
 * sphere of `sourceRadius` around the light, as seen along the reflection.
 * `toLight` is the vector from the surface to the light center. A zero radius
 * falls back to that center.
 */
vec3 pbr_sphere_l(vec3 toLight, vec3 V, vec3 N, float sourceRadius)
{
    vec3 R = reflect(-V, N);
    vec3 centerToRay = dot(toLight, R) * R - toLight;
    float rayDist = length(centerToRay);
    vec3 closest = toLight;
    if (rayDist > 1e-4) {
        closest = toLight + centerToRay * clamp(sourceRadius / rayDist, 0.0, 1.0);
    }
    return normalize(closest);
}

#endif
