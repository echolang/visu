/**
 * A direction as two numbers from -1 to 1. `gi_unoct` in visu/gi_probe.glsl is the way back.
 */
#ifndef VISU_OCTAHEDRON_GLSL
#define VISU_OCTAHEDRON_GLSL

vec2 octahedron(vec3 d)
{
    vec2 p = d.xy / (abs(d.x) + abs(d.y) + abs(d.z));
    if (d.z < 0.0) {
        p = (1.0 - abs(p.yx)) * vec2(p.x >= 0.0 ? 1.0 : -1.0, p.y >= 0.0 ? 1.0 : -1.0);
    }
    return p;
}

#endif
