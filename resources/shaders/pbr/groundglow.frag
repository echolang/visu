#version 450

// visu::graphics::GroundGlowPass: the sun's light off the ground nearby, onto what faces it. Added to
// the G-buffer's emissive, which the light pass has in hand anyway, so it costs that pass nothing.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"

layout(std140, set = 0, binding = 0) uniform GroundGlowUniforms {
    // xy the map's low corner, z one over its side in metres, w 1 inside a frame that knows its rooms
    vec4 u_map;
    // rgb what the key light puts on flat ground over pi, times the strength
    vec4 u_light;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_albedo;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_material;
// rgb the ground's colour, a the share of it that lies open to the light
layout(set = 1, binding = 4) uniform sampler2D ground_map;
layout(set = 1, binding = 5) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 12) uniform sampler2D gbuffer_ao;

// a leaf passes on what falls on its back, so a crown takes some whichever way a card faces
const float LEAF_ROUND = 0.5;
// what falls through a crown, and what the lit ground round it sends in under it
const float COVERED = 0.35;

void main()
{
    vec4 normal = texture(gbuffer_normal, v_uv);
    uint id = gbuffer_id_decode(texture(gbuffer_id, v_uv).r);
    float faces = 0.5 - 0.5 * normal.y;
    if (id == GBUFFER_ID_FOLIAGE) {
        faces = mix(faces, 0.5, LEAF_ROUND);
    }
    vec4 position = texture(gbuffer_position, v_uv);
    // the ground itself sees none of the ground: most of the screen leaves here
    if (position.a < 0.5 || faces < 0.02 || id == GBUFFER_ID_UNLIT) {
        discard;
    }

    vec2 uv = (position.xz + u_camera_position.xz - u_map.xy) * u_map.z;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        discard;
    }

    vec4 ground = textureLod(ground_map, uv, 0.0);
    vec3 occlusion = texture(gbuffer_ao, v_uv).rgb;
    float open = occlusion.r * mix(1.0, occlusion.g, u_map.w) * mix(COVERED, 1.0, ground.a) * (1.0 - normal.a);
    vec3 albedo = texture(gbuffer_albedo, v_uv).rgb * (1.0 - texture(gbuffer_material, v_uv).g);
    // additive blending weighs by alpha
    fragment_color = vec4(albedo * ground.rgb * u_light.rgb * (faces * open), 1.0);
}
