/**
 * GBuffer writes. Six colour attachments:
 *
 *   0 rgba16f  xyz camera-relative position, a coverage
 *   1 rgba16f  xyz world normal
 *   2 rgba8    rgb albedo, a how large a crown it is a picture of (1 = it is none); of skin, where
 *              the light it sees comes from (visu/self_shade.glsl)
 *   3 rgba8    r roughness, g metallic, b AO, a finish (visu/finish.glsl, 1 = plain)
 *   4 rgba16f  rgb emissive
 *   5 r8       GBufferId code / 255
 *   6 rg16f    object motion in last frame's uv (only while TAA runs; zero by default)
 *
 * Callers pass world position; this subtracts the camera so fp16 error
 * tracks distance from the eye instead of world origin. The 7-argument
 * write is opaque models. A writer whose geometry moves calls
 * `gbuffer_motion` after `gbuffer_write`; every other fragment leaves zero
 * motion, and the camera's own motion comes from the depth. Without the
 * velocity attachment (TAA off, the water mirror) location 6 is discarded.
 */
#ifndef VISU_GBUFFER_LAYOUT_GLSL
#define VISU_GBUFFER_LAYOUT_GLSL

#include "visu/camera.glsl"
#include "visu/gbuffer_id.glsl"

layout(location = 0) out vec4 gbuffer_out_position;
layout(location = 1) out vec4 gbuffer_out_normal;
layout(location = 2) out vec4 gbuffer_out_albedo;
layout(location = 3) out vec4 gbuffer_out_material;
layout(location = 4) out vec4 gbuffer_out_emissive;
layout(location = 5) out vec4 gbuffer_out_id;
layout(location = 6) out vec4 gbuffer_out_velocity;

void gbuffer_write(
    vec3 position,
    vec3 normal,
    vec3 albedo,
    float metallic,
    float roughness,
    vec3 emissive,
    float ao,
    uint id
)
{
    gbuffer_out_position = vec4(position - u_camera_position.xyz, 1.0);
    gbuffer_out_normal = vec4(normal, 0.0);
    gbuffer_out_albedo = vec4(albedo, 1.0);
    gbuffer_out_material = vec4(roughness, metallic, clamp(ao, 0.0, 1.0), 1.0);
    gbuffer_out_emissive = vec4(emissive, 1.0);
    gbuffer_out_id = vec4(gbuffer_id_encode(id), 0.0, 0.0, 1.0);
    gbuffer_out_velocity = vec4(0.0);
}

/**
 * The motion of this fragment's surface that the camera does not explain: where last frame's
 * view saw it now (`position`, world) against where it was (`previous`, world), in uv. TAA adds
 * it to the camera's motion it rebuilds from the depth.
 */
void gbuffer_motion(vec3 position, vec3 previous)
{
    vec4 now = u_prev_projection_view * vec4(position, 1.0);
    vec4 was = u_prev_projection_view * vec4(previous, 1.0);
    vec2 delta = now.xy / max(now.w, 1e-6) - was.xy / max(was.w, 1e-6);
    // NDC to uv: half the span, v runs down
    gbuffer_out_velocity = vec4(delta * vec2(0.5, -0.5), 0.0, 0.0);
}

// the same for what is thinner than a float's step far out on a map: `moved` is where it was less where it is
void gbuffer_moved(vec3 position, vec3 moved)
{
    vec4 now = u_prev_projection_view * vec4(position, 1.0);
    vec4 step_ = u_prev_projection_view * vec4(moved, 0.0);
    vec2 delta = (now.xy * step_.w - step_.xy * now.w) / max(now.w * (now.w + step_.w), 1e-6);
    gbuffer_out_velocity = vec4(delta * vec2(0.5, -0.5), 0.0, 0.0);
}

// after `gbuffer_write`: the surface's finish, plain unless a writer says so
void gbuffer_finish(float finish)
{
    gbuffer_out_material.a = finish;
}

// after `gbuffer_write`: how far up or down the light comes from that this skin sees, packed
void gbuffer_lean(float packed_lean)
{
    gbuffer_out_albedo.a = packed_lean;
}

// after `gbuffer_write`: this is a picture of a plant that fills a ball of `metres`. A plain solid
// throws its shadow, so it asks for its own light from outside of that ball (lightpass.frag)
void gbuffer_crown(float metres)
{
    gbuffer_out_albedo.a = 1.0 - clamp(metres / GBUFFER_CROWN_MOST, 1.0 / 255.0, 1.0);
}

void gbuffer_write(
    vec3 position,
    vec3 normal,
    vec3 albedo,
    float metallic,
    float roughness,
    vec3 emissive,
    float ao
)
{
    gbuffer_write(position, normal, albedo, metallic, roughness, emissive, ao, GBUFFER_ID_OPAQUE);
}

#endif
