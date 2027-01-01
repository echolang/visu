#version 450

#pragma visu variant low SMAA_PRESET_LOW=1
#pragma visu variant medium SMAA_PRESET_MEDIUM=1
#pragma visu variant ultra SMAA_PRESET_ULTRA=1

// SMAA 1x, first pass: luma edges of the display-encoded frame into rg (left, top). A pixel
// without an edge discards, so the target is cleared first. The plain program is SMAA's high
// preset; the variants are its other presets (the threshold and the searches).

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_edges;

#include "visu/aa_uniforms.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_color;

#define SMAA_RT_METRICS u_aa_metrics
#define SMAA_GLSL_4 1
#include "visu/smaa/smaa.hlsl"

void main()
{
    vec4 offset[3];
    SMAAEdgeDetectionVS(v_uv, offset);
    frag_edges = vec4(SMAALumaEdgeDetectionPS(v_uv, offset, u_color), 0.0, 0.0);
}
