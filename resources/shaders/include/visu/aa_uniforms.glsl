#ifndef VISU_AA_UNIFORMS_GLSL
#define VISU_AA_UNIFORMS_GLSL
/**
 * AaUniforms, uniform slot 0 of the post anti-aliasing passes (FXAA and SMAA's three). Mirrors
 * `AaUniforms` in src/graphics/deferred/aachain.eco; std140, vec4 members only.
 */
layout(std140, set = 0, binding = 0) uniform AaUniforms {
    // x 1 / width, y 1 / height, z width, w height of the frame being anti-aliased (SMAA's
    // SMAA_RT_METRICS)
    vec4 u_aa_metrics;
    // FXAA: x subpixel removal, y edge threshold, z edge threshold floor, w unused
    vec4 u_aa_params;
};
#endif
