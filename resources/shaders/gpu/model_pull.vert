#version 450

#pragma visu variant skinned SKINNED=1
#pragma visu variant pane PANE=1
#pragma visu variant skinned_pane SKINNED=1 PANE=1
#pragma visu variant paneform PANE=1 PANE_FORM=1
#pragma visu variant skinned_paneform SKINNED=1 PANE=1 PANE_FORM=1
#pragma visu variant pane_traced PANE=1 PANE_TRACED=1
#pragma visu variant skinned_pane_traced SKINNED=1 PANE=1 PANE_TRACED=1
#pragma visu variant parallax MODEL_PARALLAX=1
#pragma visu variant skinned_parallax SKINNED=1 MODEL_PARALLAX=1
// the depth pre-pass reuses this program unchanged (PREPASS is the fragment's): the same code
// gives the same positions, which the shading pass's depth-equal test relies on
#pragma visu variant prepass PREPASS=1
#pragma visu variant skinned_prepass SKINNED=1 PREPASS=1
// TAA's G-buffer: the same draws, plus each vertex's place last frame for the velocity
// attachment (VISU_GBUFFER_MOTION). The plain programs stay the frame without it, bit for bit
#pragma visu variant motion VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_motion SKINNED=1 VISU_GBUFFER_MOTION=1
#pragma visu variant parallax_motion MODEL_PARALLAX=1 VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_parallax_motion SKINNED=1 MODEL_PARALLAX=1 VISU_GBUFFER_MOTION=1
#pragma visu variant prepass_motion PREPASS=1 VISU_GBUFFER_MOTION=1
#pragma visu variant skinned_prepass_motion SKINNED=1 PREPASS=1 VISU_GBUFFER_MOTION=1

// visu::graphics::GpuScene's G-buffer draw: no vertex streams. Every index the triangle stage
// wrote is `(item << 6) | local`: the draw item, whose record (SceneDrawItem) names the meshlet's
// vertex list, the pose row, the material and the tint, and a meshlet-local vertex, whose arena
// word offset the vertex list holds. The vertex is placed with the instance's world matrix, skinned by the frame palette when the model is, and leaves exactly what
// pbr/model.vert hands model.frag, plus the meshlet's material for the table
layout(location = 0) out vec3 v_position;
layout(location = 1) out vec3 v_normal;
layout(location = 2) out vec4 v_tangent;
layout(location = 3) out vec2 v_uv;
layout(location = 4) out vec4 v_tint;
layout(location = 5) flat out uint v_material;
#ifdef VISU_GBUFFER_MOTION
// where this vertex was last frame (world): the previous pose row of a mover, else this pose
layout(location = 6) out vec3 v_previous;
#endif

#ifndef SKINNED
// the vertex in the frame of the whole it is part of, and that part's seed
layout(location = 7) out vec3 v_surface;
layout(location = 8) flat out uint v_seed;
#if !defined(PREPASS) && !defined(PANE)
layout(location = 9) flat out uint v_wear;
#endif
#endif

#if defined(SKINNED) && !defined(PREPASS) && !defined(PANE)
// how much shorter the pose makes the cloth here, along its u, its v and the two ways between
layout(location = 9) out vec4 v_push;
// the same place from the eye: far from the middle of the map a place in the world comes in steps as
// wide as a fifth of a pixel, and nobody can tell from that how much cloth is pushed together
layout(location = 10) out vec3 v_from_eye;
// what the person themselves hides of the light all round (visu/self_shade.glsl)
layout(location = 7) out vec4 v_shade;
#endif

#include "visu/camera.glsl"
#ifndef SKINNED
#include "visu/surface.glsl"
#include "visu/leaf_flutter.glsl"
#endif
#ifdef SKINNED
#include "visu/skin.glsl"
#include "visu/self_shade.glsl"
#include "visu/layer.glsl"
#endif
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

vec3 word3(uint at)
{
    return vec3(uintBitsToFloat(words[at]), uintBitsToFloat(words[at + 1u]), uintBitsToFloat(words[at + 2u]));
}

void main()
{
    uint index = uint(gl_VertexIndex);
    SceneDrawItem item = drawItems[index >> 6u];
    uint at = detail[item.head.x + (index & 63u)];

    vec3 position = word3(at);
    vec2 uv = vec2(uintBitsToFloat(words[at + SCENE_WORD_UV]), uintBitsToFloat(words[at + SCENE_WORD_UV + 1u]));
    vec3 normal = word3(at + SCENE_WORD_NORMAL);
    vec4 tangent = vec4(word3(at + SCENE_WORD_TANGENT), uintBitsToFloat(words[at + SCENE_WORD_TANGENT + 3u]));

    ScenePose pose = poses[item.head.y];
#ifdef SKINNED
    mat4 model = scene_world(pose);
#else
    mat4 model = scene_world(scene_lean(pose, unpackHalf2x16(item.wind.x)));
    vec2 flutter = unpackHalf2x16(item.wind.z);
    vec3 root = vec3(pose.r0.w, pose.r1.w, pose.r2.w);
#endif
#ifdef VISU_GBUFFER_MOTION
    // a mover's pose block keeps last frame's matrix in its fourth row (scene_resolve), and so
    // does a row whose writer knew it (a skin)
    mat4 previous = model;
    if ((item.extra.z & (SCENE_INSTANCE_MOVING | SCENE_INSTANCE_PREVIOUS)) != 0u) {
        previous = scene_world(poses[item.head.y + SCENE_POSE_PREVIOUS]);
    }
#ifndef SKINNED
    else if (item.wind.x != item.wind.y) {
        previous = scene_world(scene_lean(pose, unpackHalf2x16(item.wind.y)));
    }
#endif
#endif
#ifdef SKINNED
    uint j = words[at + SCENE_WORD_JOINTS];
    uvec4 joints = uvec4(j & 0xFFu, (j >> 8u) & 0xFFu, (j >> 16u) & 0xFFu, j >> 24u);
    vec4 weights = unpackUnorm4x8(words[at + SCENE_WORD_WEIGHTS]);
    model = model * skin_matrix(joints, weights, uintBitsToFloat(item.head.w));
#ifdef VISU_GBUFFER_MOTION
    // last frame's pose of the joints when it rode after this frame's palette
    float before = uintBitsToFloat(item.head.w);
    if (item.extra.w != 0u) {
        before = float(item.extra.w - 1u);
    }
    previous = previous * skin_matrix(joints, weights, before);
#endif
#endif
    vec4 world = model * vec4(position, 1.0);
#ifndef SKINNED
    if (flutter.x > 0.0) {
        world.xyz += leaf_flutter(position, root, flutter.x, abs(tangent.w), uintBitsToFloat(item.wind.w));
    }
#endif
    mat3 rotation = mat3(model);

    v_position = world.xyz;
#if defined(SKINNED) && !defined(PREPASS) && !defined(PANE)
    uvec2 change = uvec2(words[at + SCENE_WORD_CHANGE], words[at + SCENE_WORD_CHANGE + 1u]);
    v_push = vec4(0.0);
    if ((change.x & SHADE_MARK) == 0u && (change.x | change.y) != 0u) {
        // blended joints shrink everything in a bend, its outside as well, where cloth is tight. So
        // the step itself keeps its length, and only what the shares do to it tells in from out
        mat3 placed = mat3(scene_world(pose));
        float base = uintBitsToFloat(item.head.w);
        vec3 u = normalize(mat3(model) * tangent.xyz) + skin_change(joints, change.x, position, base, placed);
        vec3 v = normalize(mat3(model) * cross(tangent.xyz, normal)) * sign(tangent.w) + skin_change(joints, change.y, position, base, placed);
        v_push = 1.0 - vec4(length(u), length(u + v) * 0.70710678, length(v), length(v - u) * 0.70710678);
    }
    v_from_eye = world.xyz - u_camera_position.xyz;
#endif
    // mat3(model), not the inverse transpose: models are placed with uniform scale
    v_normal = normalize(rotation * normal);
#if defined(SKINNED) && !defined(PREPASS) && !defined(PANE)
    v_shade = self_shade_unpack(change, rotation, v_normal);
#endif
    // a leaf's tangent says in its length how open it lies in its crown (LeafDepth), beside its sign
    v_tangent = vec4(normalize(rotation * tangent.xyz), sign(tangent.w));
    v_uv = uv;
#ifdef SKINNED
    // a skin's says how many layers it lies over the bare one (visu/layer.glsl)
    v_tint = vec4(unpackHalf2x16(item.extra.x), unpackHalf2x16(item.extra.y).x, 1.0);
#else
    v_tint = vec4(unpackHalf2x16(item.extra.x), unpackHalf2x16(item.extra.y).x, abs(tangent.w));
#endif
#ifdef PREPASS
    // with the fade over it, which only this pass acts on
    v_material = item.head.z;
#else
    v_material = item.head.z & SCENE_MATERIAL_MASK;
#endif
#ifndef SKINNED
    v_surface = surface_point(item.extra.w, item.head.w, position);
    v_seed = surface_seed(item.head.w);
#if !defined(PREPASS) && !defined(PANE)
    v_wear = item.extra.y >> 16u;
#endif
#endif
#ifdef VISU_GBUFFER_MOTION
    v_previous = (previous * vec4(position, 1.0)).xyz;
#ifndef SKINNED
    if (flutter.x > 0.0) {
        v_previous += leaf_flutter(position, root, flutter.x, abs(tangent.w), uintBitsToFloat(item.wind.w) - flutter.y / WIND_ROUND);
    }
#endif
#endif

#ifdef SKINNED
    world.xyz = layer_lift(world.xyz, v_normal, tangent.w);
#endif
    gl_Position = u_projection_view * world;
    // where both levels of a fade have the same surface, the depth says which of them a pixel took
    float fresh = float((item.head.z >> SCENE_FADE_MATERIAL_SHIFT >> 8u) & 1u);
    gl_Position.z -= gl_Position.z * fresh * SCENE_FADE_NUDGE;
}
