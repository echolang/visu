#version 450

// visu::graphics::SurfaceWeatherPass: where it is wet, where water stands and where snow lies
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_mask;

#include "visu/surface_weather.glsl"
#include "visu/gbuffer_id.glsl"
#include "visu/shelter.glsl"

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 3) uniform sampler2D u_shelter_map;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_material;

float roof(vec2 xz)
{
    return shelter_height(textureLod(u_shelter_map, shelter_uv(xz, u_shelter).xy, 0.0).r, u_shelter);
}

void main()
{
    o_mask = vec4(0.0);
    vec4 position = textureLod(gbuffer_position, v_uv, 0.0);
    if (position.a < 0.5) {
        return;
    }

    uint id = gbuffer_id_decode(textureLod(gbuffer_id, v_uv, 0.0).r);
    if (id >= GBUFFER_ID_UNLIT) {
        return;
    }

    vec3 normal = textureLod(gbuffer_normal, v_uv, 0.0).xyz;
    vec3 rel = position.xyz;
    vec2 xz = rel.xz + u_camera_position.xz;
    float height = rel.y + u_camera_position.y;
    bool leaf = id == GBUFFER_ID_GRASS || id == GBUFFER_ID_FOLIAGE;

    // out in the open: a wall asks a step before itself, where the drops that hit it come down
    float open = 1.0;
    float level = 0.0;
    float mapped = shelter_uv(rel.xz, u_shelter).z;
    if (mapped > 0.0) {
        vec2 before = rel.xz + normal.xz * 0.45;
        float wide = 0.22;
        float over = 0.0;
        over += smoothstep(-0.5, -0.2, rel.y - roof(before));
        over += smoothstep(-0.5, -0.2, rel.y - roof(before + vec2(wide, wide * 0.4)));
        over += smoothstep(-0.5, -0.2, rel.y - roof(before + vec2(-wide * 0.4, wide)));
        over += smoothstep(-0.5, -0.2, rel.y - roof(before + vec2(-wide, -wide * 0.4)));
        over += smoothstep(-0.5, -0.2, rel.y - roof(before + vec2(wide * 0.4, -wide)));
        open = mix(1.0, over * 0.2, mapped);

        // how steep the ground lies here, whatever its stones do
        if (u_state.y > 0.0 && !leaf && open > 0.3) {
            vec2 lean = vec2(roof(rel.xz + vec2(0.4, 0.0)) - roof(rel.xz - vec2(0.4, 0.0)), roof(rel.xz + vec2(0.0, 0.4)) - roof(rel.xz - vec2(0.0, 0.4))) / 0.8;
            level = (1.0 - smoothstep(0.025, 0.075, length(lean))) * mapped * smoothstep(0.35, 0.75, normal.y);
        }
    }

    float broad = surface_noise(xz * 0.31).x * 0.6 + surface_noise(xz * 0.93 + 11.0).x * 0.4;
    float lumps = surface_noise(xz * 1.9 + 5.0).x;
    float fine = surface_noise(xz * 4.7 + height * 2.1).x;
    float patches = broad * 0.65 + fine * 0.35;

    // it dries in patches, and a wall takes less than the ground before it
    float faces = mix(0.5, 1.0, smoothstep(0.0, 0.6, normal.y)) * smoothstep(-0.7, -0.2, normal.y);
    float wet = smoothstep(patches * 0.55, patches * 0.55 + 0.4, u_state.x) * faces * open;

    float water = 0.0;
    if (level > 0.0) {
        // the water ends among the stones, not at a line
        float hollow = broad * 0.62 + lumps * 0.26 + fine * 0.12;
        float line = 0.98 - 0.38 * u_state.y;
        water = smoothstep(line, line + 0.13, hollow) * level * open;
        wet = max(wet, smoothstep(line - 0.14, line, hollow) * level * open * min(u_state.x * 3.0, 1.0));
    }

    float white = 0.0;
    if (u_state.z > 0.0) {
        float lies = smoothstep(0.25, 0.7, normal.y + (fine - 0.5) * 0.35);
        if (leaf) {
            // it lies on the upper side of leaves, and the grass looks out of it while it is thin
            lies = smoothstep(0.0, 0.8, normal.y + (fine - 0.5) * 0.6) * 0.85;
            if (id == GBUFFER_ID_FOLIAGE) {
                // from afar one looks between the branches: a wood is darker than the field beside it
                lies *= mix(1.0, 0.42, smoothstep(15.0, 110.0, length(rel)));
            }
        }
        white = smoothstep(patches * 0.6, patches * 0.6 + 0.4, u_state.z) * lies * open;
    }

    vec4 material = textureLod(gbuffer_material, v_uv, 0.0);
    float takes = material.r * (1.0 - material.g) * (leaf ? 0.4 : 1.0);
    o_mask = vec4(wet, water, white, takes);
}
