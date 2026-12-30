#version 450

// visu::graphics::ParticlePass: a quad a slot of every block in view, thrown away for one nobody is in. Its
// light is worked out here, once for all of it
#include "visu/air_light.glsl"
#include "visu/particle.glsl"
#include "visu/particle_view.glsl"
#include "visu/screen.glsl"
#include "visu/shadow.glsl"

layout(set = 1, binding = 11) uniform sampler2DArray u_sky_shadow;

layout(std430, set = 2, binding = 7) readonly buffer Particles {
    Particle particles[];
};

layout(std430, set = 2, binding = 9) readonly buffer Sources {
    ParticleSource sources[];
};

layout(std430, set = 2, binding = 10) readonly buffer Layers {
    ParticleLayer layers[];
};

layout(std430, set = 2, binding = 11) readonly buffer Blocks {
    uvec2 blocks[];
};

layout(location = 0) out vec2 v_at;
layout(location = 1) out vec3 v_rel;
// rgb its lit colour, w how much it covers
layout(location = 2) flat out vec4 v_body;
layout(location = 3) flat out vec4 v_cool;
layout(location = 4) flat out vec4 v_hot;
// material, pictures across and down, the picture
layout(location = 5) flat out vec4 v_sheet;
// metres it fades over, raggedness, how far the pictures move, a number of its own
layout(location = 6) flat out vec4 v_look;

const vec2 CORNERS[6] = vec2[6](
    vec2(-1.0, -1.0), vec2(1.0, -1.0), vec2(1.0, 1.0),
    vec2(-1.0, -1.0), vec2(1.0, 1.0), vec2(-1.0, 1.0)
);

float along_curve(vec4 a, vec4 b, float t)
{
    float x = t * 7.0;
    int i = min(int(x), 6);
    float from = i < 4 ? a[i] : b[i - 4];
    float to = i + 1 < 4 ? a[i + 1] : b[i - 3];
    return mix(from, to, x - float(i));
}

// whether the sun or the moon reaches `at`: one look at the finest cascade it is in
float sky_reaches(vec3 at)
{
    if (u_toward.w < 0.5) {
        return 1.0;
    }
    int c = csm_index_world(at, u_sky_space);
    vec4 clip = u_sky_space[c] * vec4(at, 1.0);
    vec3 proj = clip.xyz / clip.w;
    vec2 uv = uv_from_ndc(proj.xy);
    if (uv != clamp(uv, 0.0, 1.0) || proj.z > 1.0) {
        // past the last map nothing is known to shade it
        return 1.0;
    }
    return proj.z - 0.0008 > textureLod(u_sky_shadow, vec3(uv, float(c)), 0.0).r ? 0.0 : 1.0;
}

// a forward lobe over an even one, as haze has it
float smoke_phase(float ahead)
{
    float g = 0.45;
    float d = 1.0 + g * g - 2.0 * g * ahead;
    return 0.0796 * (0.55 + 0.45 * (1.0 - g * g) / (d * sqrt(d)));
}

void main()
{
    gl_Position = vec4(0.0, 0.0, -1.0, 0.0);
    v_at = CORNERS[gl_VertexIndex];
    v_rel = vec3(0.0);
    v_body = vec4(0.0);
    v_cool = vec4(0.0);
    v_hot = vec4(0.0);
    v_sheet = vec4(-1.0, 1.0, 1.0, 0.0);
    v_look = vec4(0.0);
    uvec2 block = blocks[uint(gl_InstanceIndex) / PARTICLE_BLOCK];
    Particle p = particles[block.y + uint(gl_InstanceIndex) % PARTICLE_BLOCK];
    if (p.age < 0.0) {
        return;
    }

    ParticleSource s = sources[block.x];
    ParticleLayer l = layers[uint(s.across.w + 0.5)];
    float t = clamp(p.age / particle_life(l.life, p.seed), 0.0, 1.0);
    float x = t * 7.0;
    int k = min(int(x), 6);
    vec4 tint = mix(l.tint[k], l.tint[k + 1], x - float(k));
    float glow = along_curve(l.glow[0], l.glow[1], t);
    float alpha = s.along.w;
    if (l.extra.y > 0.0) {
        // it lights up and goes out, each in its own time
        float beat = fract(p.age * l.extra.y * mix(0.8, 1.2, particle_number(p.seed, 14u)) + particle_number(p.seed, 15u));
        float on = beat / max(l.extra.z, 0.01);
        glow *= on < 1.0 ? smoothstep(0.0, 0.25, on) * (1.0 - smoothstep(0.45, 1.0, on)) : 0.0;
    }
    if (l.place.x > PARTICLE_AIR - 0.5) {
        // it comes in and goes at the rim of its box
        vec3 out_there = abs(p.at - s.at.xyz) / vec3(l.place.y, l.place.z, l.place.y);
        alpha *= 1.0 - smoothstep(0.7, 1.0, max(out_there.x, max(out_there.y, out_there.z)));
    }
    vec3 rel = p.at - u_camera_position.xyz;
    vec4 clip = u_particle_view * vec4(p.at, 1.0);
    if (tint.a * alpha <= 0.002 && glow * alpha <= 0.0) {
        return;
    }

    float size = along_curve(l.size[0], l.size[1], t) * mix(l.life.z, l.life.w, particle_number(p.seed, 8u));
    size *= s.late.y;
    // it is gone before the eye goes through it
    alpha *= smoothstep(0.15, 0.4 + size * 0.5, clip.w);
    float reach = (size * max(l.flow.z, 1.0) * 1.5 + length(p.way) * l.look.y) * 1.8 / min(u_projection[0][0], abs(u_projection[1][1]));
    if (alpha <= 0.0 || any(greaterThan(abs(clip.xy), vec2(clip.w + reach * u_projection[1][1])))) {
        return;
    }

    vec3 dir = normalize(rel);
    vec3 across = normalize(cross(dir, vec3(0.0, 1.0, 0.0)) + vec3(1e-5, 0.0, 0.0));
    vec3 up = cross(across, dir);
    if (l.look.w > 0.5) {
        up = normalize(vec3(0.0, 1.0, 0.0) + p.way * l.look.y);
        across = normalize(cross(dir, up) + vec3(1e-5, 0.0, 0.0));
    }
    float turn = (particle_number(p.seed, 10u) * 2.0 - 1.0) * l.eddy.z + (particle_number(p.seed, 11u) * 2.0 - 1.0) * l.eddy.w * p.age;
    if (turn != 0.0) {
        vec3 was = across;
        across = was * cos(turn) + up * sin(turn);
        up = up * cos(turn) - was * sin(turn);
    }

    float tall = size * 0.5;
    float wide = tall * l.flow.z;
    // metres a pixel covers there
    float pixel = clip.w * 2.0 / (abs(u_projection[1][1]) * u_target.y);
    float least = pixel * 0.7;
    float thin = min(wide / least, 1.0);
    alpha *= thin * thin;
    wide = max(wide, least);
    tall = max(tall, least);
    if (l.look.y > 0.0 && l.look.w < 0.5) {
        // drawn out along its way on the picture
        vec3 way = p.way - dir * dot(p.way, dir);
        float speed = length(way);
        if (speed > 0.01) {
            up = way / speed;
            across = normalize(cross(up, dir));
            float long_part = tall + speed * l.look.y * 0.5;
            // as bright in all as the dot it is drawn out of
            alpha *= mix(1.0, tall / long_part, 0.6);
            tall = long_part;
        }
    }

    v_rel = rel + across * (v_at.x * wide) + up * ((v_at.y + l.look.z) * tall);
    // the light is that of the middle of what is seen
    vec3 middle = rel + up * (l.look.z * tall);
    vec3 light = vec3(0.0);
    if (l.hot.w > 0.0 && tint.a > 0.0) {
        vec4 seen = u_particle_view * vec4(middle + u_camera_position.xyz, 1.0);
        vec2 screen = clamp(uv_from_ndc(seen.xy / max(seen.w, 0.05)) * u_resolution.xy, vec2(0.0), u_resolution.xy - 1.0);
        light = u_ambient.rgb * l.extra.x;
        light += u_key.rgb * (smoke_phase(dot(dir, u_toward.xyz)) * sky_reaches(middle + u_camera_position.xyz));
        light += air_lamps(middle, screen, seen.w, u_cluster_head, u_cluster_z, u_vsm, 0.09, 0.12);
        light *= l.hot.w;
    }

    v_body = vec4(tint.rgb * light, tint.a * alpha);
    v_cool = vec4(l.cool.rgb * (glow * alpha), l.cool.w);
    v_hot = vec4(l.hot.rgb * (glow * alpha), 0.0);
    float pictures = l.sheet.y * l.sheet.z;
    float begins = l.flow.y > 0.5 ? particle_number(p.seed, 12u) * pictures : 0.0;
    v_sheet = vec4(l.sheet.x, l.sheet.y, l.sheet.z, begins + t * max(pictures * l.sheet.w - 1.0, 0.0));
    v_look = vec4(max(l.look.x, 0.001), l.ground.w, l.flow.x, particle_number(p.seed, 13u));
    gl_Position = u_particle_view * vec4(v_rel + u_camera_position.xyz, 1.0);
}
