#version 450

#pragma visu variant low FXAA_QUALITY=0
#pragma visu variant high FXAA_QUALITY=2
#pragma visu variant ultra FXAA_QUALITY=3

// FXAA over the display-encoded frame, after Timothy Lottes' FXAA 3.11 quality path: find the
// local contrast, skip pixels under the threshold, pick the edge's orientation, walk both ways
// along it until the luma leaves the edge pair, and resample across the edge by how far this
// pixel sits from the nearer end. A subpixel term softens single-pixel features. The walk's
// step table is the variant's (`FXAA_QUALITY`: presets 10, 12, 29 and 39); the plain program
// is preset 12. Luma is computed from rgb, since alpha carries the scene's coverage.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_color;

#include "visu/aa_uniforms.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_color;

#ifndef FXAA_QUALITY
#define FXAA_QUALITY 1
#endif

#if FXAA_QUALITY == 0
#define FXAA_STEPS 3
const float FXAA_STEP[FXAA_STEPS] = float[](1.5, 3.0, 12.0);
#elif FXAA_QUALITY == 1
#define FXAA_STEPS 5
const float FXAA_STEP[FXAA_STEPS] = float[](1.0, 1.5, 2.0, 4.0, 12.0);
#elif FXAA_QUALITY == 2
#define FXAA_STEPS 12
const float FXAA_STEP[FXAA_STEPS] = float[](1.0, 1.5, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 2.0, 4.0, 8.0);
#else
#define FXAA_STEPS 12
const float FXAA_STEP[FXAA_STEPS] = float[](1.0, 1.0, 1.0, 1.0, 1.0, 1.5, 2.0, 2.0, 2.0, 2.0, 4.0, 8.0);
#endif

float fxaa_luma(vec3 c)
{
    return dot(c, vec3(0.299, 0.587, 0.114));
}

float fxaa_tap(vec2 uv)
{
    return fxaa_luma(textureLod(u_color, uv, 0.0).rgb);
}

void main()
{
    vec2 rcp = u_aa_metrics.xy;
    vec2 uv = v_uv;
    vec4 centre = textureLod(u_color, uv, 0.0);
    float lumaM = fxaa_luma(centre.rgb);
    // v runs top-down, so -y is the row above
    float lumaN = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(0, -1)).rgb);
    float lumaS = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(0, 1)).rgb);
    float lumaW = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(-1, 0)).rgb);
    float lumaE = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(1, 0)).rgb);

    float lumaMax = max(max(max(lumaN, lumaS), max(lumaW, lumaE)), lumaM);
    float lumaMin = min(min(min(lumaN, lumaS), min(lumaW, lumaE)), lumaM);
    float range = lumaMax - lumaMin;
    if (range < max(u_aa_params.z, lumaMax * u_aa_params.y)) {
        frag_color = centre;
        return;
    }

    float lumaNW = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(-1, -1)).rgb);
    float lumaNE = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(1, -1)).rgb);
    float lumaSW = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(-1, 1)).rgb);
    float lumaSE = fxaa_luma(textureLodOffset(u_color, uv, 0.0, ivec2(1, 1)).rgb);

    // the subpixel blend: how far the centre stands out of its 3x3 lowpass
    float lumaNS = lumaN + lumaS;
    float lumaWE = lumaW + lumaE;
    float lowpass = (2.0 * (lumaNS + lumaWE) + (lumaNW + lumaNE + lumaSW + lumaSE)) / 12.0;
    float subpix = clamp(abs(lowpass - lumaM) / range, 0.0, 1.0);
    subpix = (-2.0 * subpix + 3.0) * subpix * subpix;
    subpix = subpix * subpix * u_aa_params.x;

    // horizontal edge (a run along x) against vertical, from second differences
    float edgeH = abs(-2.0 * lumaW + lumaNW + lumaSW)
        + 2.0 * abs(-2.0 * lumaM + lumaNS)
        + abs(-2.0 * lumaE + lumaNE + lumaSE);
    float edgeV = abs(-2.0 * lumaN + lumaNW + lumaNE)
        + 2.0 * abs(-2.0 * lumaM + lumaWE)
        + abs(-2.0 * lumaS + lumaSW + lumaSE);
    bool horizontal = edgeH >= edgeV;

    float lumaA = horizontal ? lumaN : lumaW;
    float lumaB = horizontal ? lumaS : lumaE;
    float gradientA = abs(lumaA - lumaM);
    float gradientB = abs(lumaB - lumaM);
    float across = horizontal ? rcp.y : rcp.x;
    // the edge lies toward the steeper neighbour
    bool towardA = gradientA >= gradientB;
    float gradient = max(gradientA, gradientB);
    float lumaPair = towardA ? lumaA : lumaB;
    if (towardA) {
        across = -across;
    }

    vec2 base = uv;
    vec2 along = vec2(rcp.x, 0.0);
    if (horizontal) {
        base.y += across * 0.5;
    } else {
        base.x += across * 0.5;
        along = vec2(0.0, rcp.y);
    }

    float edgeLuma = (lumaM + lumaPair) * 0.5;
    float scaled = gradient * 0.25;
    vec2 posN = base - along * FXAA_STEP[0];
    vec2 posP = base + along * FXAA_STEP[0];
    float endN = fxaa_tap(posN) - edgeLuma;
    float endP = fxaa_tap(posP) - edgeLuma;
    bool doneN = abs(endN) >= scaled;
    bool doneP = abs(endP) >= scaled;
    for (int i = 1; i < FXAA_STEPS; ++i) {
        if (doneN && doneP) {
            break;
        }
        if (!doneN) {
            posN -= along * FXAA_STEP[i];
            endN = fxaa_tap(posN) - edgeLuma;
            doneN = abs(endN) >= scaled;
        }
        if (!doneP) {
            posP += along * FXAA_STEP[i];
            endP = fxaa_tap(posP) - edgeLuma;
            doneP = abs(endP) >= scaled;
        }
    }

    float distN = horizontal ? uv.x - posN.x : uv.y - posN.y;
    float distP = horizontal ? posP.x - uv.x : posP.y - uv.y;
    bool nearN = distN < distP;
    float dist = min(distN, distP);
    float span = distN + distP;
    // the nearer end has to turn the way the centre does, or this pixel is not on that edge
    bool centreBelow = lumaM - edgeLuma < 0.0;
    bool good = ((nearN ? endN : endP) < 0.0) != centreBelow;
    float offset = good ? 0.5 - dist / span : 0.0;
    offset = max(offset, subpix);

    vec2 shifted = uv;
    if (horizontal) {
        shifted.y += offset * across;
    } else {
        shifted.x += offset * across;
    }
    frag_color = vec4(textureLod(u_color, shifted, 0.0).rgb, centre.a);
}
