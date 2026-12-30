#version 450
#extension GL_EXT_nonuniform_qualifier : require

#pragma visu variant motion VISU_GBUFFER_MOTION=1

// a hair as the light pass knows hair: lit by the head's shape, glinting along its own way
layout(location = 0) in vec3 v_position;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec3 v_along;
layout(location = 3) in vec3 v_side;
layout(location = 4) in vec4 v_strand;
layout(location = 5) flat in uint v_material;
#ifdef VISU_GBUFFER_MOTION
layout(location = 6) in vec3 v_previous;
#endif
layout(location = 7) in float v_over;

#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#include "visu/gbuffer_layout.glsl"
#include "visu/people_surface.glsl"
#include "visu/self_shade.glsl"

void main()
{
    ModelMaterial mat = materials[v_material];
    vec3 along = normalize(v_along);
    vec3 n = normalize(v_normal);
    n = normalize(n - along * dot(n, along) + v_side * v_strand.x * 0.30);
    PersonPixel p = people_hair(mat, vec3(v_strand.z, v_strand.w, 0.5), n, v_side, -along, v_strand.y);
    p.ao = self_shade_hair(v_over, p.albedo * p.albedo);
    gbuffer_write(v_position, p.normal, p.albedo, p.metallic, p.roughness, vec3(0.0), p.ao, p.id);
    gbuffer_finish(p.finish);
#ifdef VISU_GBUFFER_MOTION
    gbuffer_motion(v_position, v_previous);
#endif
}
