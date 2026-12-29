/**
 * What a material's parallax goes by, the same for all of a view. Mirrors visu::graphics::ParallaxUniforms.
 */
#ifndef VISU_PARALLAX_LIGHT_GLSL
#define VISU_PARALLAX_LIGHT_GLSL

layout(std140, set = 0, binding = 3) uniform ParallaxUniforms {
    // toward the light that has the shadows, w 1 where the heights throw some
    vec4 u_parallax_key;
    // x of each material's fade, the share it reaches
    vec4 u_parallax_reach;
};

#endif
