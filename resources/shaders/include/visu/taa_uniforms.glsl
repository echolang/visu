#ifndef VISU_TAA_UNIFORMS_GLSL
#define VISU_TAA_UNIFORMS_GLSL
/**
 * TaaUniforms, uniform slot 0 of TAA's resolve. Mirrors `TaaUniforms` in
 * src/graphics/deferred/taa.eco; std140, mat4 and vec4 members only.
 */
layout(std140, set = 0, binding = 0) uniform TaaUniforms {
    // this frame's jittered inverse projection-view: the depth was rasterised with it
    mat4 u_taa_inverse_projection_view;
    // this frame's and last frame's unjittered projection-view
    mat4 u_taa_projection_view;
    mat4 u_taa_prev_projection_view;
    // xyz the eye, w 1 when the history holds last frame
    vec4 u_taa_eye;
    // xyz last frame's eye
    vec4 u_taa_prev_eye;
    // x 1 / width, y 1 / height, z width, w height
    vec4 u_taa_metrics;
    // x history weight, y the spread below it, z sharpening, w disocclusion tolerance
    vec4 u_taa_params;
    // x the debug view: 0 the frame, 1 the motion, 2 the history kept or dropped
    vec4 u_taa_debug;
#ifdef TAA_UPSCALE
    // xy the shaded scene's width and height, zw this frame's jitter in its pixels, y down
    vec4 u_taa_source;
#endif
};
#endif
