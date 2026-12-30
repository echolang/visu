/**
 * Camera uniforms at slot 1. Mirrors visu::graphics::CameraUniforms;
 * std140 with mat4 and vec4 members only, so the Echo struct needs no
 * padding. Published by CameraSystem, pushed by GBufferPass.
 */
#ifndef VISU_CAMERA_GLSL
#define VISU_CAMERA_GLSL

layout(std140, set = 0, binding = 1) uniform CameraUniforms {
    mat4 u_projection;
    mat4 u_view;
    mat4 u_projection_view;
    mat4 u_inverse_projection;
    mat4 u_inverse_projection_view;
    // xyz world position of the camera
    vec4 u_camera_position;
    // width, height, 1/width, 1/height in device pixels
    vec4 u_resolution;
    // last frame's unjittered projection-view (this frame's without a history), for reprojection
    mat4 u_prev_projection_view;
    // the projection's sub-pixel shift in NDC in xy (zero without TAA); z the render scale less one:
    // a texture read with its derivatives times 1 + z is as sharp as at the output's size; w what a metre
    // counts through its lens, less one
    vec4 u_jitter;
};

// what a metre counts through this camera's lens (visu::graphics::LensView): whatever fades by metres
// takes them times this
float camera_lens()
{
    return 1.0 + u_jitter.w;
}

#endif
