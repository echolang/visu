/**
 * A tangent space normal from the red and green of its map. The map may hold just the two (cook
 * format `normal`), so z is worked out and never read.
 */
#ifndef VISU_NORMAL_MAP_GLSL
#define VISU_NORMAL_MAP_GLSL

vec3 tangent_normal(vec2 texel)
{
    vec2 lean = texel * 2.0 - 1.0;
    return vec3(lean, sqrt(max(1.0 - dot(lean, lean), 0.0)));
}

#endif
