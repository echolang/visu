#version 450
#extension GL_EXT_nonuniform_qualifier : require

#pragma visu variant motion VISU_GBUFFER_MOTION=1

// a rooted hair (strand_root.vert) as the light pass knows hair
layout(location = 0) in vec3 v_position;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec3 v_along;
layout(location = 3) in vec3 v_side;
layout(location = 4) in vec4 v_strand;
layout(location = 5) flat in uint v_material;
#ifdef VISU_GBUFFER_MOTION
layout(location = 6) in vec3 v_previous;
#endif
layout(location = 7) in vec2 v_shade;
layout(location = 8) flat in float v_light;

#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#include "visu/gbuffer_layout.glsl"
#include "visu/people_surface.glsl"

// what the row's colour was mixed with by its grey (hair cards take the mean of both)
const vec3 SILVER = vec3(0.48, 0.47, 0.45);

void main()
{
    ModelMaterial mat = materials[v_material];
    float grey = clamp(mat.factors.w, 0.0, 1.0);
    // here a hair is white or it is not
    vec3 root = max(mat.base_color.rgb - SILVER * grey, vec3(0.0)) / max(1.0 - grey, 0.02);
    vec3 tip = max(mat.emissive.rgb - SILVER * grey, vec3(0.0)) / max(1.0 - grey, 0.02);
    vec3 pale = vec3(0.95, 0.86, 0.73);
    // the pigment goes first and the warmth last
    mat.base_color.rgb = mix(root, pale, v_shade.y * v_shade.y);
    mat.emissive.rgb = mix(tip, pale, v_shade.y * v_shade.y);
    float fair = smoothstep(0.03, 0.22, dot(mat.base_color.rgb, vec3(0.30, 0.59, 0.11)));
    vec3 along = normalize(v_along);
    vec3 n = normalize(v_normal);
    n = normalize(n - along * dot(n, along) + v_side * v_strand.x * 0.45);
    PersonPixel p = people_hair(mat, vec3(mix(mix(0.50, 0.85, v_strand.z) * mix(1.0, 0.55, fair), mix(0.16, 0.42, v_strand.z), v_shade.y), v_strand.w, 0.5), n, v_side, -along, v_strand.y);
    // stored as its root
    p.albedo *= sqrt(mix(v_light, clamp(v_light, 0.65, 1.3), v_shade.y));
    // no beard is one hue: some of its hairs are redder than the head's
    float own = fract(v_strand.w * 13.7);
    p.albedo *= sqrt(mix(vec3(1.0), vec3(1.25, 1.0, 0.84), own * own * (1.0 - v_shade.y)));
    // no two glint alike
    float chance = fract(v_strand.w * 5.3);
    float glint = mix(0.15, 0.85, smoothstep(0.3, 0.9, v_strand.w));
    p.roughness = 1.0 - HAIR_OPEN * v_strand.z * mix(glint, 0.8, v_shade.y);
    // the light in a dark beard is that of the sky and hardly its own
    p.albedo = mix(p.albedo, vec3(dot(p.albedo, vec3(0.30, 0.59, 0.11))), mix(0.52, 0.22, fair) * (1.0 - v_shade.y));
    // fair hair is honey where it lies in its own shade, never green
    p.albedo *= mix(vec3(1.0), vec3(1.05, 0.965, 0.95), fair * (1.0 - v_shade.y));
    // one in some twenty has so little pigment that light comes through it
    p.albedo = min(p.albedo + 0.10 * smoothstep(0.93, 0.98, chance) * smoothstep(0.35, 0.9, v_strand.y) * (1.0 - v_shade.y), vec3(1.0));
    // a white one passes on what falls into the beard
    p.ao = mix(clamp(v_shade.x, 0.05, 1.0), 1.0, 0.6 * v_shade.y);
    gbuffer_write(v_position, p.normal, p.albedo, p.metallic, p.roughness, vec3(0.0), p.ao, p.id);
    gbuffer_finish(p.finish);
#ifdef VISU_GBUFFER_MOTION
    gbuffer_moved(v_position, v_previous);
#endif
}
