#version 450

// Fills the cloud volumes once, eight slices a draw: rg the big lumps of this slice and the next,
// ba the smaller ones. The `detail` variant fills the fine volume, whose ba is unused.
#pragma visu variant detail CLOUD_DETAIL=1

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 slice_0;
layout(location = 1) out vec4 slice_1;
layout(location = 2) out vec4 slice_2;
layout(location = 3) out vec4 slice_3;
layout(location = 4) out vec4 slice_4;
layout(location = 5) out vec4 slice_5;
layout(location = 6) out vec4 slice_6;
layout(location = 7) out vec4 slice_7;

#include "visu/cloud_noise.glsl"

layout(std140, set = 0, binding = 0) uniform CloudShapeUniforms {
    // x the first slice of this draw, y slices of the volume, z points taken in a texel along a
    // side, w one over this level's side
    vec4 u_slices;
};

// lumps spend most of their time near the middle: spread that part over 0 to 1
float spread(float v)
{
    return clamp((v - 0.24) / 0.5, 0.0, 1.0);
}

vec2 lumps(vec3 p)
{
#ifdef CLOUD_DETAIL
    return vec2(spread(cloud_lumps(p, 5, 40u)), 0.0);
#else
    float soft = cloud_perlin(p * 4.0, 4, 11u) * 0.6 + cloud_perlin(p * 8.0, 8, 12u) * 0.3
        + cloud_perlin(p * 16.0, 16, 13u) * 0.15;
    float big = cloud_lumps(p, 7, 20u);
    // lumps that lean on each other where the soft noise is high and part where it is low
    return vec2(spread(big + soft * 0.45), spread(cloud_lumps(p, 16, 30u)));
#endif
}

// a coarser level is the mean of up to two by two points under its texel, made here and not halved
// from the finer one: Vulkan has no mip chain for an array
vec2 averaged(float slice)
{
    int side = int(u_slices.z);
    vec2 sum = vec2(0.0);
    for (int y = 0; y < side; y++) {
        for (int x = 0; x < side; x++) {
            vec2 off = ((vec2(x, y) + 0.5) / u_slices.z - 0.5) * u_slices.w;
            sum += lumps(vec3(v_uv + off, slice / u_slices.y));
        }
    }
    return sum / (u_slices.z * u_slices.z);
}

void main()
{
    vec2 at[9];
    for (int k = 0; k < 9; k++) {
        at[k] = averaged(u_slices.x + float(k));
    }
    slice_0 = vec4(at[0].x, at[1].x, at[0].y, at[1].y);
    slice_1 = vec4(at[1].x, at[2].x, at[1].y, at[2].y);
    slice_2 = vec4(at[2].x, at[3].x, at[2].y, at[3].y);
    slice_3 = vec4(at[3].x, at[4].x, at[3].y, at[4].y);
    slice_4 = vec4(at[4].x, at[5].x, at[4].y, at[5].y);
    slice_5 = vec4(at[5].x, at[6].x, at[5].y, at[6].y);
    slice_6 = vec4(at[6].x, at[7].x, at[6].y, at[7].y);
    slice_7 = vec4(at[7].x, at[8].x, at[7].y, at[8].y);
}
