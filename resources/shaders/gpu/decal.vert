#version 450

// visu::graphics::DecalPass: a box for every decal row, thrown away here when it is no decal, off
// screen or smaller than a few pixels
struct DecalGpu {
    // xyz the middle in the world, w the material's index
    vec4 middle;
    // half the box in the world; w how much is left, how wet, a number of its own
    vec4 across;
    vec4 up;
    vec4 along;
    // rgb, w 1 for a decal
    vec4 tint;
};

layout(std430, set = 2, binding = 0) readonly buffer Decals {
    DecalGpu decals[];
};

layout(std140, set = 0, binding = 0) uniform DecalUniforms {
    // x pixels a metre covers from a metre away, y the least pixels a decal is drawn at
    vec4 u_lens;
};

layout(location = 0) flat out vec4 v_middle;
layout(location = 1) flat out vec4 v_across;
layout(location = 2) flat out vec4 v_up;
layout(location = 3) flat out vec4 v_along;
layout(location = 4) flat out vec4 v_tint;

#include "visu/camera.glsl"

// two triangles a side, counter-clockwise from outside
const int CORNERS[36] = int[36](
    1, 3, 7, 1, 7, 5,
    0, 4, 6, 0, 6, 2,
    2, 6, 7, 2, 7, 3,
    0, 1, 5, 0, 5, 4,
    4, 5, 7, 4, 7, 6,
    0, 2, 3, 0, 3, 1
);

void main()
{
    DecalGpu d = decals[gl_InstanceIndex];
    v_middle = d.middle;
    v_across = d.across;
    v_up = d.up;
    v_along = d.along;
    v_tint = d.tint;
    gl_Position = vec4(0.0, 0.0, -1.0, 0.0);
    if (d.tint.w < 0.5) {
        return;
    }

    float radius = sqrt(dot(d.across.xyz, d.across.xyz) + dot(d.along.xyz, d.along.xyz) + dot(d.up.xyz, d.up.xyz));
    float away = max(distance(d.middle.xyz, u_camera_position.xyz) - radius, 0.05);
    float pixels = 2.0 * radius * u_lens.x / away;
    if (pixels < u_lens.y) {
        return;
    }

    vec4 clip = u_projection_view * vec4(d.middle.xyz, 1.0);
    float side = clip.w + radius * 2.0;
    vec2 room = vec2(radius * u_projection[0][0], radius * abs(u_projection[1][1]));
    if (clip.w < -radius || abs(clip.x) > side + room.x || abs(clip.y) > side + room.y) {
        return;
    }

    // it comes in over the next few pixels instead of all at once
    v_tint.w = clamp((pixels - u_lens.y) / max(u_lens.y, 0.001), 0.0, 1.0);
    int c = CORNERS[gl_VertexIndex];
    vec3 at = d.middle.xyz
        + d.across.xyz * ((c & 1) != 0 ? 1.0 : -1.0)
        + d.up.xyz * ((c & 2) != 0 ? 1.0 : -1.0)
        + d.along.xyz * ((c & 4) != 0 ? 1.0 : -1.0);
    gl_Position = u_projection_view * vec4(at, 1.0);
}
