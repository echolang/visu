#version 450

// visu::graphics::GpuScene's G-buffer draw for a class of impostors (`Material.impostor`): each
// meshlet is one square whose corners say only where the model's middle is and how far it
// reaches. The square is set up facing the eye in front of the ball the model fits in, just large
// enough to cover it, so the fragment's own depth always lies behind it
layout(location = 0) out vec3 v_position;
layout(location = 1) flat out uint v_material;
layout(location = 2) flat out uint v_item;
layout(location = 3) flat out vec4 v_ball;

#include "visu/camera.glsl"
#include "visu/scene_lod.glsl"

layout(std430, set = 2, binding = 0) readonly buffer Words {
    uint words[];
};

layout(std430, set = 2, binding = 1) readonly buffer Detail {
    uint detail[];
};

layout(std430, set = 2, binding = 4) readonly buffer Poses {
    ScenePose poses[];
};

layout(std430, set = 2, binding = 5) readonly buffer DrawItems {
    SceneDrawItem drawItems[];
};

vec3 corner_at(uint first, uint i)
{
    uint at = detail[first + i];
    return vec3(uintBitsToFloat(words[at]), uintBitsToFloat(words[at + 1u]), uintBitsToFloat(words[at + 2u]));
}

void main()
{
    uint index = uint(gl_VertexIndex);
    SceneDrawItem item = drawItems[index >> 6u];
    uint first = item.head.x;
    uint corner = index & 63u;

    // the four corners in any order: their mean is the middle, and each lies sqrt(2) reaches off
    vec3 middle = (corner_at(first, 0u) + corner_at(first, 1u) + corner_at(first, 2u) + corner_at(first, 3u)) * 0.25;
    uint at = detail[first + corner];
    vec2 uv = vec2(uintBitsToFloat(words[at + SCENE_WORD_UV]), uintBitsToFloat(words[at + SCENE_WORD_UV + 1u]));
    float reach = length(corner_at(first, 0u) - middle) * 0.70710678;

    ScenePose pose = poses[item.head.y];
    mat4 model = scene_world(pose);
    vec2 lean = unpackHalf2x16(item.wind.x);
    vec3 centre = (model * vec4(middle, 1.0)).xyz;
    centre.xz += lean * (centre.y - pose.r1.w);
    float ball = reach * length(model[0].xyz);
    // the square covers the ball the wind pulled out of round
    float radius = ball * (1.0 + length(lean));
    vec3 to_eye = u_camera_position.xyz - centre;
    float away = max(length(to_eye), radius * 1.05);
    vec3 front = to_eye / max(length(to_eye), 1e-6);
    vec3 right = abs(front.y) > 0.999 ? vec3(1.0, 0.0, 0.0) : normalize(vec3(front.z, 0.0, -front.x));
    vec3 up = cross(front, right);
    // the ball's outline where the square stands, one reach nearer
    float side = radius * (away - radius) / sqrt(away * away - radius * radius);
    vec2 c = uv * 2.0 - 1.0;
    vec3 world = centre + front * radius + (right * c.x + up * c.y) * side;

    v_position = world;
    v_material = item.head.z & SCENE_MATERIAL_MASK;
    v_item = index >> 6u;
    v_ball = vec4(centre, ball);
    gl_Position = u_projection_view * vec4(world, 1.0);
}
