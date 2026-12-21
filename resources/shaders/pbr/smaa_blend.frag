#version 450

// SMAA 1x, last pass: blends each pixel with its neighbours by the weights of the pass before,
// into the frame the outline and the UI draw over. Alpha carries the scene's coverage through.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_color;

#include "visu/aa_uniforms.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_color;
layout(set = 1, binding = 1) uniform sampler2D u_weights;

#define SMAA_RT_METRICS u_aa_metrics
#define SMAA_GLSL_4 1
#include "visu/smaa/smaa.hlsl"

void main()
{
    vec4 offset;
    SMAANeighborhoodBlendingVS(v_uv, offset);
    frag_color = SMAANeighborhoodBlendingPS(v_uv, offset, u_color, u_weights);
}
