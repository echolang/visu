#version 450

// a material with a height map and relief marches it: parallax occlusion on every map sample
#pragma visu variant parallax MODEL_PARALLAX=1
#pragma visu variant skinned_parallax SKINNED=1 MODEL_PARALLAX=1

layout(location = 0) in vec3 v_position;
layout(location = 1) in vec3 v_normal;
layout(location = 2) in vec4 v_tangent;
layout(location = 3) in vec2 v_uv;
layout(location = 4) in vec4 v_tint;

// visu::graphics::ModelMaterialData, one upload per material batch
layout(std140, set = 0, binding = 0) uniform ModelMaterialData {
    // rgb albedo fallback, a alpha cutoff (0 = opaque)
    vec4 u_base_color;
    // roughness, metallic, map presence flags, parallax relief in tiles
    vec4 u_factors;
    // uv scale, parallax most steps and as its fraction the height that lies on the mesh, parallax fade in metres
    vec4 u_uv_scale;
    // rgb multiplies the emissive map. Zero writes black and skips the sample. a: the share of a marched
    // surface's own shadows
    vec4 u_emissive;
};

layout(set = 1, binding = 0) uniform sampler2D map_albedo;
layout(set = 1, binding = 1) uniform sampler2D map_normal;
layout(set = 1, binding = 2) uniform sampler2D map_roughness;
layout(set = 1, binding = 3) uniform sampler2D map_metallic;
layout(set = 1, binding = 4) uniform sampler2D map_ao;
layout(set = 1, binding = 5) uniform sampler2D map_alpha;
layout(set = 1, binding = 7) uniform sampler2D map_emissive;

#include "visu/gbuffer_layout.glsl"
#include "visu/normal_map.glsl"

#ifdef MODEL_PARALLAX
// visu::graphics::MODEL_HEIGHT_SLOT
layout(set = 1, binding = 6) uniform sampler2D map_height;

#include "visu/parallax.glsl"
#include "visu/parallax_light.glsl"

// where on the height map this pixel is, and tiles from its lowest to its highest
vec2 g_uv;
float g_lod;
float g_depth;
// the height that lies on the mesh
float g_middle;
// the marched uv jumps from stone to stone: every map is read with the derivatives it had before
vec2 g_dx;
vec2 g_dy;

float height_at(vec2 off)
{
    return (textureLod(map_height, g_uv + off, g_lod).r - g_middle) * g_depth;
}

#define PARALLAX_HEIGHT height_at
#define PARALLAX_MARCH height_march
#include "visu/parallax_march.glsl"

#define MAP_SAMPLE(map, uv) textureGrad(map, uv, g_dx, g_dy)
#else
#define MAP_SAMPLE(map, uv) texture(map, uv)
#endif

const int MAP_ALBEDO = 1;
const int MAP_NORMAL = 2;
const int MAP_ROUGHNESS = 4;
const int MAP_METALLIC = 8;
const int MAP_AO = 16;
const int MAP_ALPHA = 32;

void main()
{
    vec2 uv = v_uv * u_uv_scale.xy;
    int flags = int(u_factors.z + 0.5);

    vec3 n = normalize(v_normal);
    if (!gl_FrontFacing) {
        n = -n;
    }

    vec3 t = normalize(v_tangent.xyz);
    t = normalize(t - n * dot(n, t));
    vec3 b = cross(n, t) * v_tangent.w;

#ifdef MODEL_PARALLAX
    vec3 to_eye = u_camera_position.xyz - v_position;
    float near_by = parallax_fade(length(to_eye), u_uv_scale.w * u_parallax_reach.x);
    g_dx = dFdx(uv);
    g_dy = dFdy(uv);
    float held = 0.0;
    float open = 1.0;
    if (near_by > 0.001) {
        g_uv = uv;
        g_lod = parallax_lod(g_dx, g_dy, vec2(textureSize(map_height, 0)));
        g_depth = u_factors.w * near_by;
        g_middle = fract(u_uv_scale.z);
        ParallaxField field = parallax_field(g_depth, g_middle, floor(u_uv_scale.z), 0.6 * near_by, u_emissive.a * u_parallax_key.w * near_by);
        // the bitangent goes up the picture, as normal maps have it, and v down
        vec3 down = -b;
        ParallaxHit hit = height_march(field, parallax_view(t, down, n, normalize(to_eye)), parallax_view(t, down, n, u_parallax_key.xyz));
        uv += hit.at;
        held = hit.held;
        open = hit.open;
    }
#endif

    vec3 albedo = u_base_color.rgb;
    float alpha = 1.0;
    if ((flags & MAP_ALBEDO) != 0) {
        vec4 sampled = MAP_SAMPLE(map_albedo, uv);
        albedo = sampled.rgb;
        alpha = sampled.a;
    }

    if ((flags & MAP_ALPHA) != 0) {
        alpha = MAP_SAMPLE(map_alpha, uv).r;
    }

    // cut-out: the cutoff is the material's, 0 disables the test
    if (u_base_color.a > 0.0 && alpha < u_base_color.a) {
        discard;
    }

    albedo *= v_tint.rgb;

    if ((flags & MAP_NORMAL) != 0) {
        vec3 tn = tangent_normal(MAP_SAMPLE(map_normal, uv).rg);
        n = normalize(mat3(t, b, n) * tn);
    }

    float roughness = u_factors.x;
    if ((flags & MAP_ROUGHNESS) != 0) {
        roughness = MAP_SAMPLE(map_roughness, uv).r;
    }

    float metallic = u_factors.y;
    if ((flags & MAP_METALLIC) != 0) {
        metallic = MAP_SAMPLE(map_metallic, uv).r;
    }

    float ao = 1.0;
    if ((flags & MAP_AO) != 0) {
        ao = MAP_SAMPLE(map_ao, uv).r;
    }

#ifdef MODEL_PARALLAX
    ao *= open;
    albedo *= parallax_dim(open);
#endif

    vec3 emissive = vec3(0.0);
    if (dot(u_emissive.rgb, vec3(1.0)) > 0.0) {
        emissive = u_emissive.rgb * MAP_SAMPLE(map_emissive, uv).rgb;
    }

    gbuffer_write(v_position, n, albedo, metallic, roughness, emissive, ao);
#ifdef MODEL_PARALLAX
    gbuffer_out_normal.a = held;
#endif
}
