/**
 * The uniform of the kernels that smear what moves (visu::graphics::MotionBlurParams, std140).
 */
#ifndef VISU_MOTION_PARAMS_GLSL
#define VISU_MOTION_PARAMS_GLSL

layout(std140, set = 0, binding = 0) uniform MotionBlurParams {
    // this frame's jittered inverse projection-view: the depth was rasterised with it
    mat4 u_inverse_projection_view;
    // this frame's and last frame's unjittered projection-view
    mat4 u_projection_view;
    mat4 u_prev_projection_view;
    vec4 u_eye;
    // xy the picture's size, z the share of a frame the shutter is open, w the longest smear in pixels
    vec4 u_shutter;
    // xy the tiles, z pixels along the side of one, w the most taps along a smear
    vec4 u_tiles;
};

#endif
