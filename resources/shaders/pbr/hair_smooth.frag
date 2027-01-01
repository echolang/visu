#version 450

/**
 * Hairs are thinner than a pixel, so what is drawn of them are dots and steps. Each hair's light is spread
 * here a millimetre or two along the way it runs, and hardly across it: dots join to a strand, and tips and the edges of a
 * beard fade into what lies behind them. It runs over the lit scene before TAA, which then has little to
 * even out (visu::graphics::HairSmoothPass). Everything without a hair beside it passes through.
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/screen.glsl"
#include "visu/gbuffer_id.glsl"
#include "visu/people_surface.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_scene;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_material;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_depth;

layout(std140, set = 0, binding = 0) uniform HairSmooth {
    // metres along a hair, pixels of that at most, pixels across it, metres one may lie behind another
    vec4 u_reach;
    // the shade hair throws on skin beside it: metres it reaches, how dark, the turn of its taps this frame
    vec4 u_shade;
};

const int SHADE_TAPS = 12;
const float HAIR_CODE = float(GBUFFER_ID_HAIR) / 255.0;

float away(ivec2 px)
{
    float d = texelFetch(gbuffer_depth, px, 0).r;
    return 1.0 / max(abs(u_inverse_projection[2][3] * d + u_inverse_projection[3][3]), 1e-6);
}

// where a pixel's surface is, seen from the eye
vec3 place(ivec2 px, ivec2 size, float depth)
{
    vec2 ndc = ndc_from_uv((vec2(px) + 0.5) / vec2(size)) / vec2(u_projection[0][0], abs(u_projection[1][1]));
    return vec3(ndc * depth, -depth);
}

// what the hairs before this skin leave of its light: they stand some millimetres off it, and the light mostly
// comes from above, so more of it is lost under them than over them
vec3 shaded(ivec2 px, ivec2 size, float depth, bool hair)
{
    float reach = min(u_shade.x * abs(u_projection[1][1]) * 0.5 * float(size.y) / depth, 40.0);
    if (reach < 1.5) {
        return vec3(1.0);
    }
    float turn = u_shade.z + 6.2831853 * fract(52.9829189 * fract(dot(vec2(px), vec2(0.06711056, 0.00583715))));
    vec3 skin = place(px, size, depth);
    vec3 up = mat3(u_view) * normalize(texelFetch(gbuffer_normal, px, 0).xyz);
    float cover = 0.0;
    for (int i = 0; i < SHADE_TAPS; ++i) {
        // most of them close by: between roots it is dark whatever lies above
        float r = 1.0 + (float(i) + 0.5) / float(SHADE_TAPS) * reach;
        float a = float(i) * 2.39996323 + turn;
        ivec2 at = clamp(px + ivec2(vec2(cos(a) * r, sin(a) * r - 0.35 * max(r - 2.0, 0.0))), ivec2(0), size - 1);
        if (gbuffer_id_decode(texelFetch(gbuffer_id, at, 0).r) == GBUFFER_ID_HAIR) {
            // over the skin, not nearer the eye: a slope is not a gap
            float high = dot(place(at, size, away(at)) - skin, up);
            // a hair asks for the skin it lies on
            cover += (hair ? 1.0 : smoothstep(-0.0006, 0.0004, high)) * (1.0 - smoothstep(0.008, 0.03, high));
        }
    }
    // among single hairs light gets to the skin from all sides, among many from none
    cover = pow(cover / float(SHADE_TAPS), 1.5) * u_shade.y;
    // brown, not orange: light that comes through hair has lost its red, and skin in shade would glow between them
    return pow(vec3(1.0 - min(cover, 0.88)), vec3(1.16, 1.0, 0.92));
}

bool hairs(vec4 ids)
{
    return any(lessThan(abs(ids - HAIR_CODE), vec4(0.5 / 255.0)));
}

void main()
{
    ivec2 px = ivec2(gl_FragCoord.xy);
    ivec2 size = textureSize(u_scene, 0);
    vec4 here = texelFetch(u_scene, px, 0);
    uint id = gbuffer_id_decode(texelFetch(gbuffer_id, px, 0).r);
    vec3 shade = vec3(1.0);
    if (u_shade.y > 0.0 && (id == GBUFFER_ID_SKIN || id == GBUFFER_ID_HAIR)) {
        shade = shaded(px, size, away(px), id == GBUFFER_ID_HAIR);
    }
    fragment_color = id == GBUFFER_ID_SKIN ? vec4(here.rgb * shade, here.a) : here;
    vec2 one = 1.0 / vec2(size);
    if (!hairs(textureGather(gbuffer_id, v_uv + one * vec2(-1.0, -1.0), 0)) && !hairs(textureGather(gbuffer_id, v_uv + one * vec2(1.0, -1.0), 0))
        && !hairs(textureGather(gbuffer_id, v_uv + one * vec2(-1.0, 1.0), 0)) && !hairs(textureGather(gbuffer_id, v_uv + one, 0))) {
        return;
    }

    float depth = away(px);
    vec2 ndc = ndc_from_uv(v_uv) / vec2(u_projection[0][0], abs(u_projection[1][1]));
    vec3 sum = vec3(0.0);
    float weight = 0.0;
    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            ivec2 at = px + ivec2(x, y);
            if (any(lessThan(at, ivec2(0))) || any(greaterThanEqual(at, size))) {
                continue;
            }
            float there = away(at);
            // what lies well behind gives nothing to what stands before it
            if (there > depth + u_reach.w) {
                continue;
            }
            vec2 off = vec2(x, y);
            float w;
            uint what = gbuffer_id_decode(texelFetch(gbuffer_id, at, 0).r);
            if (what == GBUFFER_ID_HAIR) {
                vec3 n = normalize(texelFetch(gbuffer_normal, at, 0).xyz);
                float turn = (texelFetch(gbuffer_material, at, 0).r - 0.5) * 6.2831853;
                vec3 a, b;
                people_frame(n, a, b);
                vec3 t = mat3(u_view) * (a * cos(turn) + b * sin(turn));
                // as it runs on the screen, y down
                vec2 way = vec2(t.x + t.z * ndc.x, -(t.y + t.z * ndc.y));
                float shown = length(way);
                way = shown > 1e-4 ? way / shown : vec2(0.0, 1.0);
                float metre = abs(u_projection[1][1]) * 0.5 * float(size.y) / there;
                float far = max(min(u_reach.x * metre, u_reach.y) * min(shown, 1.0), u_reach.z);
                float along = dot(off, way);
                float across = dot(off, vec2(-way.y, way.x));
                // spread, not multiplied: a lone hair stays as dark as it was
                w = u_reach.z / far * exp(-0.5 * (along * along / (far * far) + across * across / (u_reach.z * u_reach.z)));
            } else {
                w = exp(-0.5 * dot(off, off) / (u_reach.z * u_reach.z));
            }
            // the shade changes slowly: what falls on this pixel falls on the skin beside it
            vec3 c = texelFetch(u_scene, at, 0).rgb * (what == GBUFFER_ID_SKIN ? shade : vec3(1.0));
            // a glint must not outweigh all round it
            w /= 1.0 + max(c.r, max(c.g, c.b));
            sum += c * w;
            weight += w;
        }
    }
    fragment_color.rgb = sum / max(weight, 1e-6);
}
