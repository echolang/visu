/**
 * What the kernels that make a ReceiverMask share. Mirrors visu::graphics::ReceiverMarkParams.
 */
#ifndef VISU_RECEIVER_MARK_GLSL
#define VISU_RECEIVER_MARK_GLSL

#include "visu/receivers.glsl"

// pieces the view's ray is cut into inside a cascade
#define RECEIVER_SLICES 4

layout(std140, set = 0, binding = 0) uniform ReceiverMarkParams {
    mat4 u_light[RECEIVER_CASCADES];
    // from a point on screen to the world, jitter included
    mat4 u_inverse_view;
    // xyz the eye, w metres to the far plane
    vec4 u_eye;
    // per cascade: metres from the eye its slice runs from and to, metres a lookup may stand off its point
    vec4 u_slice[RECEIVER_CASCADES];
    // x, y how a depth turns into metres: y / (depth + x), z how far waves shift the mirror's picture
    vec4 u_depth;
    // xy the size of the occluders' depth, z 1 when there is water that mirrors
    ivec4 u_size;
    // its plane and its box
    vec4 u_water;
    vec4 u_water_lo;
    vec4 u_water_hi;
};

// a cell holds one more than the depth, as the bits of a float: 0 is a cell nobody looks at
layout(std430, set = 2, binding = 0) buffer Cells {
    uint cells[];
};

#endif
