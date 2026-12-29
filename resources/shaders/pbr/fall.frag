#version 450

// visu::graphics::FallPass: the shape of a drop, of the drops of a bunch, of a splash or a flake
layout(location = 0) in vec2 v_at;
layout(location = 1) in vec3 v_rel;
layout(location = 2) flat in vec4 v_seed;
layout(location = 3) flat in vec4 v_light;
layout(location = 4) flat in vec4 v_kind;

layout(location = 0) out vec4 o_color;

#include "visu/fall.glsl"

layout(set = 1, binding = 1) uniform sampler2D u_position;
layout(set = 1, binding = 2) uniform sampler2D u_shelter_map;

// drops across a bunch, flakes in a flurry
const float LANES = 11.0;
const float FLAKES = 9.0;

void main()
{
    int kind = int(v_kind.x + 0.5);
    float shape = 0.0;
    if (kind == FALL_DROPS) {
        float lies = 1.0 - v_at.x * v_at.x;
        shape = lies * (1.0 - smoothstep(0.35, 1.0, abs(v_at.y)));
    } else if (kind == FALL_FLAKES) {
        shape = 1.0 - smoothstep(0.35, 1.0, length(v_at));
    } else if (kind == FALL_SPLASHES) {
        // drops thrown up in a ring, seen from the side
        float t = v_kind.y;
        vec2 at = vec2(v_at.x, v_at.y * 0.5 + 0.5);
        for (int i = 0; i < 5; i++) {
            float spread = (float(i) - 2.0) / 2.2 + (fract(v_seed.x * float(i + 3) * 7.3) - 0.5) * 0.3;
            float jump = 2.6 * (0.6 + 0.4 * fract(v_seed.y * float(i + 1) * 5.7));
            vec2 drop = vec2(spread * (0.25 + t * 0.7), jump * t * (1.0 - t));
            shape += 0.8 * (1.0 - smoothstep(0.03, 0.14, length((at - drop) * vec2(1.0, 0.8))));
        }
        // and the crown itself in the first moment
        float rim = 0.25 + t * 0.7;
        shape += (1.0 - smoothstep(0.0, 0.6, t)) * (1.0 - smoothstep(0.03, 0.12, abs(length(at * vec2(1.0, 3.2)) - rim)));
        shape = min(shape, 1.0);
    } else if (kind == FALL_BUNCHES) {
        float lane = (v_at.x * 0.5 + 0.5) * LANES;
        vec4 h = fall_hash(uint(floor(lane)) + uint(v_seed.x * 65535.0) * 16u);
        float metres = 2.0 * v_kind.z / LANES;
        float pixel = max(fwidth(lane), 1e-4);
        float half_width = max(0.0016 / metres, pixel * 0.5);
        float line = 1.0 - smoothstep(half_width * 0.5, half_width * 1.5, abs(fract(lane) - (0.2 + 0.6 * h.x)));
        float along = v_at.y * v_kind.w;
        float centre = (h.y * 2.0 - 1.0) * (v_kind.w - 0.4);
        float len = 0.1 + 0.16 * h.z;
        shape = line * (1.0 - smoothstep(len * 0.4, len, abs(along - centre)));
        shape *= min(0.0032 / metres / pixel, 1.0);
    } else {
        vec2 grid = (v_at * 0.5 + 0.5) * FLAKES;
        vec2 cell = floor(grid);
        vec4 h = fall_hash(uint(cell.x) + uint(cell.y) * 16u + uint(v_seed.x * 65535.0) * 256u);
        float metres = 2.0 * v_kind.z / FLAKES;
        float pixel = max(fwidth(grid.x), 1e-4);
        float radius = max(0.007 / metres, pixel * 0.7);
        shape = 1.0 - smoothstep(radius * 0.4, radius, length(fract(grid) - (0.2 + 0.6 * h.xy)));
        shape *= min(0.007 / metres / (pixel * 0.7), 1.0);
    }

    float alpha = shape * v_light.a;
    if (alpha < 0.002) {
        discard;
    }

    vec4 surface = textureLod(u_position, gl_FragCoord.xy * u_toward.w * u_resolution.zw, 0.0);
    float gap = surface.a > 0.5 ? length(surface.xyz) - length(v_rel) : 1e5;
    if (gap < (kind == FALL_SPLASHES ? -0.06 : 0.0)) {
        discard;
    }

    if (kind == FALL_BUNCHES || kind == FALL_FLURRIES) {
        vec3 uv = shelter_uv(v_rel.xz, u_shelter);
        if (uv.z > 0.0 && v_rel.y < shelter_height(textureLod(u_shelter_map, uv.xy, 0.0).r, u_shelter)) {
            discard;
        }
        // a bunch ends softly where it meets something
        alpha *= clamp(gap / 0.4, 0.0, 1.0);
    }

    o_color = vec4(v_light.rgb * alpha, alpha);
}
