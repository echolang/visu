#version 450
#extension GL_EXT_nonuniform_qualifier : require

// the surface of a far model out of its atlas (visu/impostor.glsl): the eye's ray is laid through
// the three pictures nearest to where the eye stands, each moved once by the height it finds there
// so the pictures agree on where the surface is, and what they show is mixed. Colour, normal and
// depth come out as the mesh would have given them, so it lights, fogs and meets the ground like it
layout(location = 0) in vec3 v_position;
layout(location = 1) flat in uint v_material;
layout(location = 2) flat in uint v_item;
layout(location = 3) flat in vec4 v_ball;

// the square stands in front of everything it shows
layout(depth_greater) out float gl_FragDepth;

#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#include "visu/gbuffer_layout.glsl"
#include "visu/scene_lod.glsl"
#include "visu/dissolve.glsl"
#include "visu/impostor.glsl"
#include "visu/leaf.glsl"

layout(std430, set = 2, binding = 4) readonly buffer Poses {
    ScenePose poses[];
};

layout(std430, set = 2, binding = 5) readonly buffer DrawItems {
    SceneDrawItem drawItems[];
};

void main()
{
    ModelMaterial mat = materials[v_material];
    SceneDrawItem item = drawItems[v_item];
    bool drops = dissolve_drops(item.head.z >> SCENE_FADE_MATERIAL_SHIFT, gl_FragCoord.xy);
    mat4 world = scene_world(poses[item.head.y]);
    // placed with uniform scale: the transpose over it turns world to model
    mat3 turn = mat3(world) / length(world[0].xyz);

    // the ray in the model's frame, in reaches from its middle
    vec3 from = u_camera_position.xyz - v_ball.xyz;
    vec3 way = v_position - u_camera_position.xyz;
    // the pictures show it upright: bend the ray back instead of the tree, by the shear it leans with
    vec2 lean = unpackHalf2x16(item.wind.x);
    from.xz -= lean * from.y;
    way.xz -= lean * way.y;
    vec3 eye = from * turn / v_ball.w;
    vec3 ray = way * turn / v_ball.w;

    float n = mat.factors.w;
    vec2 cell[3];
    vec3 weight;
    impostor_pictures(impostor_place(normalize(eye)), n, cell, weight);

    vec4 colour = vec4(0.0);
    vec3 normal = vec3(0.0);
    float along = 0.0;
    for (int i = 0; i < 3; i++) {
        vec3 d = impostor_direction(cell[i] / (n - 1.0) * 2.0 - 1.0);
        vec3 right;
        vec3 up;
        impostor_axes(d, right, up);
        float eye_height = dot(eye, d);
        float fall = -dot(ray, d);
        float t = eye_height / fall;
        vec3 p = eye + ray * t;
        vec2 q = vec2(dot(p, right), dot(p, up));

        // a picture never blurs past eight texels a side: its neighbours would bleed in
        vec2 toAtlas = vec2(0.5, -0.5) / n;
        vec2 dx = dFdx(q) * toAtlas;
        vec2 dy = dFdy(q) * toAtlas;
        float longest = max(length(dx), length(dy));
        float most = 0.125 / n;
        if (longest > most) {
            dx *= most / longest;
            dy *= most / longest;
        }

        vec2 origin = (cell[i] + 0.5) / n;
        vec2 uv = origin + clamp(q, -0.985, 0.985) * toAtlas;
        float height = table_sample_grad(mat.maps0.y, MODEL_TABLE_SAMPLER, uv, dx, dy).a * 2.0 - 1.0;
        t = (eye_height - height) / fall;
        p = eye + ray * t;
        q = vec2(dot(p, right), dot(p, up));
        bool inside = max(abs(q.x), abs(q.y)) < 0.985;
        uv = origin + clamp(q, -0.985, 0.985) * toAtlas;
        vec4 seen = table_sample_grad(mat.maps0.x, MODEL_TABLE_SAMPLER, uv, dx, dy);
        vec4 shape = table_sample_grad(mat.maps0.y, MODEL_TABLE_SAMPLER, uv, dx, dy);
        float share = inside ? weight[i] * seen.a : 0.0;
        colour += vec4(seen.rgb * share, share);
        normal += (shape.xyz * 2.0 - 1.0) * share;
        along += (eye_height - (shape.a * 2.0 - 1.0)) / fall * share;
    }

    if (drops || colour.a < mat.base_color.a) {
        discard;
    }

    vec3 position = u_camera_position.xyz + (v_position - u_camera_position.xyz) * (along / colour.a);
    vec4 clip = u_projection_view * vec4(position, 1.0);
    gl_FragDepth = max(clip.z / clip.w, gl_FragCoord.z);

    vec3 albedo = colour.rgb / colour.a * vec3(unpackHalf2x16(item.extra.x), unpackHalf2x16(item.extra.y).x);
    int flags = int(mat.factors.z + 0.5);
    uint kind = (flags & MODEL_LEAF) != 0 ? GBUFFER_ID_FOLIAGE : GBUFFER_ID_OPAQUE;
    gbuffer_write(position, normalize(turn * normal), albedo, mat.factors.y, mat.factors.x, vec3(0.0), 1.0, kind);
    gbuffer_crown(v_ball.w);
    // a picture knows no depth in the crown, but where its surface lies: the further in, the deeper
    float reach = length((position - v_ball.xyz) / v_ball.w);
    gbuffer_finish(kind == GBUFFER_ID_FOLIAGE ? leaf_pack(mat.detail.w, smoothstep(0.10, 0.90, reach)) : mat.detail.w);
}
