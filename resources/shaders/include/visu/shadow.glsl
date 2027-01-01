/**
 * Cascaded shadow sampling for the deferred light pass.
 * Splits are view-space Z (negative, more negative is farther).
 * Light projection is clipZeroOne: z is already 0..1. xy goes through
 * uv_from_ndc, because the map's v runs top-down while NDC +Y is up;
 * without that flip a receiver reads the map mirrored about the cascade
 * centre and the terrain shadows itself in straight-edged wedges.
 */
#ifndef VISU_SHADOW_GLSL
#define VISU_SHADOW_GLSL

#include "visu/screen.glsl"

#ifndef VISU_SHADOW_CASCADES
#define VISU_SHADOW_CASCADES 5
#endif

// metres every receiver keeps off its caster, whatever the texel
const float SHADOW_LEAST = 0.03;

int csm_index_world(vec3 world, mat4 light_space[VISU_SHADOW_CASCADES])
{
    for (int i = 0; i < VISU_SHADOW_CASCADES; ++i) {
        vec4 clip = light_space[i] * vec4(world, 1.0);
        if (clip.w <= 0.0) {
            continue;
        }
        vec3 proj = clip.xyz / clip.w;
        vec2 uv = uv_from_ndc(proj.xy);
        if (proj.z < 0.0 || proj.z > 1.0) {
            continue;
        }
        if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
            continue;
        }
        return i;
    }
    return VISU_SHADOW_CASCADES - 1;
}

int csm_index(float depth, vec4 splits)
{
    int shadow_index = 0;
    if (depth < splits.x) {
        shadow_index = 1;
    }
    if (depth < splits.y) {
        shadow_index = 2;
    }
    if (depth < splits.z) {
        shadow_index = 3;
    }
    if (depth < splits.w) {
        shadow_index = 4;
    }
    return shadow_index;
}

// `even` (visu::graphics::SunShadows.smooth) weights the nine taps by how much of each texel lies
// under a square two texels wide round the point, so an edge moves with the point. Without it every
// tap counts the same and the edge moves in whole texels
float shadow_gather(
    sampler2DArray shadowmap,
    vec3 world_position,
    vec3 normal,
    vec3 light_dir,
    mat4 light_space,
    int shadow_index,
    bool even
)
{
    // off its surface by the size of a texel of this cascade: a surface tilted to the light climbs
    // that much between the taps. Along the normal, not toward the light: a point on a wall moves
    // into the room and stays under its roof, however thin the roof is and wide the texel
    float metre = length(vec3(light_space[0][2], light_space[1][2], light_space[2][2]));
    float wide = length(vec3(light_space[0][0], light_space[1][0], light_space[2][0]));
    float metres = 2.0 / (wide * float(textureSize(shadowmap, 0).x));
    float facing = clamp(dot(normal, light_dir), 0.0, 1.0);
    vec3 off = normal * (metres * (0.5 + 2.0 * sqrt(1.0 - facing * facing)));
    float bias = metre * SHADOW_LEAST;

    vec4 clip = light_space * vec4(world_position + off, 1.0);
    if (clip.w <= 0.0) {
        return 0.0;
    }
    vec3 proj = clip.xyz / clip.w;
    vec2 uv = uv_from_ndc(proj.xy);
    float current_depth = proj.z;

    if (current_depth > 1.0) {
        return 0.0;
    }

    // a tap past this face is not a sample of it; dividing by nine would count it as lit
    float shadow = 0.0;
    float taps = 0.0;
    vec3 texel = 1.0 / vec3(textureSize(shadowmap, 0));
    vec2 before = vec2(1.0);
    vec2 after = vec2(1.0);
    if (even) {
        vec2 size = vec2(textureSize(shadowmap, 0).xy);
        vec2 at = uv * size;
        after = fract(at);
        before = 1.0 - after;
        // from the middle of the texel, or the sampler may round to another one than the weights did
        uv = (floor(at) + 0.5) / size;
    }
    for (int x = -1; x <= 1; ++x) {
        for (int y = -1; y <= 1; ++y) {
            vec2 sample_uv = uv + vec2(x, y) * texel.xy;
            if (sample_uv.x < 0.0 || sample_uv.x > 1.0 || sample_uv.y < 0.0 || sample_uv.y > 1.0) {
                continue;
            }
            float closest = texture(shadowmap, vec3(sample_uv, float(shadow_index))).r;
            float weight = (x < 0 ? before.x : x > 0 ? after.x : 1.0) * (y < 0 ? before.y : y > 0 ? after.y : 1.0);
            shadow += current_depth - bias > closest ? weight : 0.0;
            taps += weight;
        }
    }
    if (taps == 0.0) {
        return 0.0;
    }
    return clamp(shadow / taps, 0.0, 1.0);
}

float shadow_sample(
    sampler2DArray shadowmap,
    vec3 world_position,
    vec3 normal,
    vec3 light_dir,
    mat4 light_space,
    int shadow_index,
    bool even
)
{
    return shadow_gather(
        shadowmap,
        world_position,
        normal,
        light_dir,
        light_space,
        shadow_index,
        even
    );
}

#endif
