#version 450
#extension GL_EXT_nonuniform_qualifier : require

// visu::graphics::DecalPass: the stain on the surface this pixel shows, blended into its colour and gloss
layout(location = 0) flat in vec4 v_middle;
layout(location = 1) flat in vec4 v_across;
layout(location = 2) flat in vec4 v_up;
layout(location = 3) flat in vec4 v_along;
layout(location = 4) flat in vec4 v_tint;

layout(location = 0) out vec4 decal_albedo;
layout(location = 1) out vec4 decal_material;

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"
#include "visu/bindless.glsl"
#include "visu/material_table.glsl"

layout(std140, set = 0, binding = 0) uniform DecalUniforms {
    vec4 u_lens;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_id;

float decal_hash(vec2 p)
{
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float decal_noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(decal_hash(i), decal_hash(i + vec2(1.0, 0.0)), f.x),
        mix(decal_hash(i + vec2(0.0, 1.0)), decal_hash(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

void main()
{
    vec2 screen = gl_FragCoord.xy * u_resolution.zw;
    vec4 position = textureLod(gbuffer_position, screen, 0.0);
    if (position.a < 0.5) {
        discard;
    }

    uint id = gbuffer_id_decode(textureLod(gbuffer_id, screen, 0.0).r);
    if (id != GBUFFER_ID_OPAQUE && id != GBUFFER_ID_TERRAIN) {
        discard;
    }

    vec3 from = position.xyz + (u_camera_position.xyz - v_middle.xyz);
    vec3 box = vec3(
        dot(from, v_across.xyz) / dot(v_across.xyz, v_across.xyz),
        dot(from, v_up.xyz) / dot(v_up.xyz, v_up.xyz),
        dot(from, v_along.xyz) / dot(v_along.xyz, v_along.xyz)
    );
    if (any(greaterThan(abs(box), vec3(1.0)))) {
        discard;
    }

    // a side of a chair leg inside the box takes nothing, a tilted tile still does
    vec3 normal = textureLod(gbuffer_normal, screen, 0.0).xyz;
    float faces = smoothstep(0.35, 0.65, dot(normal, normalize(v_up.xyz)));
    faces *= 1.0 - smoothstep(0.7, 1.0, abs(box.y));
    if (faces <= 0.0) {
        discard;
    }

    vec2 uv = box.xz * 0.5 + 0.5;
    ModelMaterial mat = materials[uint(v_middle.w + 0.5)];
    // the box's edge would throw off derivatives, so the mip comes from the distance
    float metres = length(position.xyz) / u_lens.x;
    float slant = max(abs(dot(normalize(position.xyz), normal)), 0.25);
    float wide = 2.0 * min(length(v_across.xyz), length(v_along.xyz));
    float texels = float(textureSize(sampler2D(u_tableTextures[nonuniformEXT(mat.maps0.x)], u_tableSamplers[0]), 0).x);
    float lod = max(log2(metres / slant * texels / max(wide, 0.001)), 0.0);
    int flags = int(mat.factors.z + 0.5);
    vec4 colour = vec4(mat.base_color.rgb, 1.0);
    if ((flags & MODEL_MAP_ALBEDO) != 0) {
        colour = table_sample_lod(mat.maps0.x, MODEL_TABLE_SAMPLER, uv, lod);
    }
    if ((flags & MODEL_MAP_ALPHA) != 0) {
        colour.a = table_sample_lod(mat.maps1.y, MODEL_TABLE_SAMPLER, uv, lod).r;
    }
    float rough = mat.factors.x;
    if ((flags & MODEL_MAP_ROUGHNESS) != 0) {
        rough *= table_sample_lod(mat.maps0.z, MODEL_TABLE_SAMPLER, uv, lod).r;
    } else if ((flags & MODEL_MAP_NORMAL) != 0) {
        // a stain packs its gloss beside its relief
        rough = table_sample_lod(mat.maps0.y, MODEL_TABLE_SAMPLER, uv, lod).b;
    }

    // what is thin goes first, in patches
    vec2 spot = box.xz * vec2(length(v_across.xyz), length(v_along.xyz)) + v_along.w * 37.0;
    float patches = decal_noise(spot * 9.0) * 0.65 + decal_noise(spot * 31.0) * 0.35;
    float left = v_across.w;
    float holds = left >= 1.0 ? 1.0 : smoothstep(0.0, 0.22, left * 1.22 - (1.0 - colour.a * 0.45) * patches);
    float stain = colour.a * holds * faces * v_tint.w;

    // wet: a round spot with a ragged rim, dark and shining, under what is left of the stain
    float rim = length(box.xz) + (patches - 0.5) * 0.35;
    float wet = v_up.w * (1.0 - smoothstep(0.72, 0.95, rim)) * faces * v_tint.w;

    float over = stain + (1.0 - stain) * wet * 0.42;
    float gloss = max(stain, wet);
    if (gloss < 0.004) {
        discard;
    }
    decal_albedo = vec4(colour.rgb * v_tint.rgb * stain / max(over, 0.0001), over);
    decal_material = vec4(mix(rough, 0.09, wet), 0.0, 1.0, gloss);
}
