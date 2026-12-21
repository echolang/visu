#version 450

#pragma visu variant low SMAA_PRESET_LOW=1
#pragma visu variant medium SMAA_PRESET_MEDIUM=1
#pragma visu variant ultra SMAA_PRESET_ULTRA=1

// SMAA 1x, second pass: the blending weights of every edge, from the edge searches and the
// precomputed area and search tables (`smaatables.eco`). The plain program is SMAA's high
// preset; the variants are its other presets (search steps, diagonals, corners).

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_weights;

#include "visu/aa_uniforms.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_edges;
layout(set = 1, binding = 1) uniform sampler2D u_area;
layout(set = 1, binding = 2) uniform sampler2D u_search;

#define SMAA_RT_METRICS u_aa_metrics
#define SMAA_GLSL_4 1
#include "visu/smaa/smaa.hlsl"

void main()
{
    vec2 pixcoord;
    vec4 offset[3];
    SMAABlendingWeightCalculationVS(v_uv, pixcoord, offset);
    frag_weights = SMAABlendingWeightCalculationPS(v_uv, pixcoord, offset, u_edges, u_area, u_search, vec4(0.0));
}
