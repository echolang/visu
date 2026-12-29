#version 450

// visu::graphics::FallPass: one quad a drop, a bunch of drops, a splash or a flake, all worked out from
// the instance's number. Thrown away behind the eye, too far off and under a roof.
#include "visu/fall.glsl"

layout(set = 1, binding = 1) uniform sampler2D u_position;
layout(set = 1, binding = 2) uniform sampler2D u_shelter_map;

layout(location = 0) out vec2 v_at;
layout(location = 1) out vec3 v_rel;
layout(location = 2) flat out vec4 v_seed;
// rgb the light, a the opacity
layout(location = 3) flat out vec4 v_light;
// x the kind, y the age of a splash, z metres across, w metres along
layout(location = 4) flat out vec4 v_kind;

const vec2 CORNERS[6] = vec2[6](
    vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0),
    vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0)
);

float roof(vec2 xz)
{
    vec3 uv = shelter_uv(xz, u_shelter);
    if (uv.z <= 0.0) {
        return -1e6;
    }
    return shelter_height(textureLod(u_shelter_map, uv.xy, 0.0).r, u_shelter);
}

void main()
{
    gl_Position = vec4(0.0, 0.0, -1.0, 0.0);
    v_at = CORNERS[gl_VertexIndex];
    v_rel = vec3(0.0);
    v_light = vec4(0.0);
    int kind = int(u_look.x + 0.5);
    float side = u_box.w;
    float now = u_ambient.w;
    v_seed = fall_hash(uint(gl_InstanceIndex));
    float age = 0.0;
    vec3 place = v_seed.xyz;
    if (kind == FALL_SPLASHES) {
        // each spot is used a third of a second, then its number stands for another
        float turn = now / 0.33 + v_seed.w;
        age = fract(turn);
        place = fall_hash(uint(gl_InstanceIndex) * 7919u + uint(floor(turn))).xyz;
    }

    vec3 rel = (fract(place + u_box.xyz) - 0.5) * side;
    bool snow = kind == FALL_FLAKES || kind == FALL_FLURRIES;
    if (snow) {
        // it does not fall straight
        vec2 sway = v_seed.xy * 6.2831 + now * (0.7 + v_seed.zw * 0.9);
        rel.xz += vec2(sin(sway.x), cos(sway.y)) * 0.22;
    }

    if (kind == FALL_SPLASHES) {
        if (u_shelter.w <= 0.0) {
            return;
        }
        rel.y = roof(rel.xz);
        // what is drawn there may lie a little over the map: a road, a coarser level
        vec4 seen = u_projection_view * vec4(rel + u_camera_position.xyz, 1.0);
        if (seen.w <= 0.1) {
            return;
        }
        vec2 uv = uv_from_ndc(seen.xy / seen.w);
        vec4 surface = textureLod(u_position, uv, 0.0);
        if (surface.a > 0.5 && distance(surface.xz, rel.xz) < 0.25 + length(rel) * 0.03) {
            float up = surface.y - rel.y;
            rel.y += abs(up) < 0.3 ? up : 0.0;
        }
    }

    float away = length(rel);
    float reach = side * 0.5;
    if (away < 0.35 || away > reach) {
        return;
    }

    if (kind != FALL_SPLASHES && kind != FALL_BUNCHES && kind != FALL_FLURRIES && rel.y < roof(rel.xz)) {
        return;
    }

    vec4 clip = u_projection_view * vec4(rel + u_camera_position.xyz, 1.0);
    float room = side * 0.05;
    if (clip.w < 0.05 || any(greaterThan(abs(clip.xy), vec2(clip.w + room)))) {
        return;
    }

    vec3 dir = rel / away;
    // metres a pixel covers here
    float pixel = clip.w * 2.0 / (abs(u_projection[1][1]) * u_resolution.y);
    vec3 along = vec3(0.0, 1.0, 0.0);
    vec3 across = normalize(cross(along, dir) + vec3(1e-5, 0.0, 0.0));
    float wide = u_look.y;
    float tall = u_look.y;
    float alpha = 1.0;
    if (kind == FALL_DROPS) {
        vec3 way = u_velocity.xyz;
        float speed = max(length(way), 0.1);
        along = way / speed;
        across = normalize(cross(along, dir) + vec3(1e-5, 0.0, 0.0));
        wide *= 0.7 + 0.6 * v_seed.w;
        tall = speed * u_velocity.w * (0.7 + 0.6 * v_seed.x);
        // looked at along its way it is a dot
        alpha = 0.34 * smoothstep(0.05, 0.4, 1.0 - abs(dot(along, dir)));
        alpha *= smoothstep(0.35, 1.2, away) * (1.0 - smoothstep(reach * 0.7, reach, away));
    } else if (kind == FALL_BUNCHES) {
        vec3 way = u_velocity.xyz;
        along = normalize(way);
        across = normalize(cross(along, dir) + vec3(1e-5, 0.0, 0.0));
        wide = 0.9;
        tall = 1.7;
        alpha = 0.3 * smoothstep(reach * 0.22, reach * 0.36, away) * (1.0 - smoothstep(reach * 0.7, reach, away));
    } else if (kind == FALL_SPLASHES) {
        wide = 0.026 * (0.5 + 0.9 * v_seed.y) * (0.45 + age * 0.75);
        tall = 0.02 * (0.5 + 0.9 * v_seed.y);
        rel.y += tall * 0.9;
        alpha = 0.42 * (1.0 - age) * (1.0 - smoothstep(reach * 0.5, reach, away));
    } else {
        along = normalize(cross(dir, across));
        if (kind == FALL_FLAKES) {
            wide *= 0.55 + 0.9 * v_seed.w * v_seed.w;
            tall = wide;
            alpha = 0.95 * smoothstep(0.35, 0.9, away) * (1.0 - smoothstep(reach * 0.7, reach, away));
        } else {
            wide = 1.5;
            tall = 1.5;
            alpha = 0.9 * smoothstep(reach * 0.22, reach * 0.36, away) * (1.0 - smoothstep(reach * 0.7, reach, away));
        }
    }

    if (kind != FALL_BUNCHES && kind != FALL_FLURRIES) {
        // never under a pixel wide, but as much fainter
        float least = pixel * 0.6;
        alpha *= min(wide / least, 1.0);
        wide = max(wide, least);
        tall = max(tall, least);
    }

    if (alpha < 0.004) {
        return;
    }

    vec2 screen = uv_from_ndc(clip.xy / clip.w) * u_resolution.xy;
    vec3 light = fall_daylight(dir);
    if (kind == FALL_SPLASHES) {
        light *= 0.8;
    }
    light += fall_lamps(rel, clamp(screen, vec2(0.0), u_resolution.xy - 1.0), clip.w);
    v_light = vec4(light * (snow ? 1.25 : 1.0), alpha * u_look.z);
    v_kind = vec4(u_look.x, age, wide, tall);
    v_rel = rel + across * (v_at.x * wide) + along * (v_at.y * tall);
    gl_Position = u_projection_view * vec4(v_rel + u_camera_position.xyz, 1.0);
}
