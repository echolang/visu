#version 450
#extension GL_EXT_nonuniform_qualifier : require

// without a sheet, for a picture in which none has one: naming every map of the scene costs the CPU
#pragma visu variant plain PARTICLE_PLAIN=1

// visu::graphics::ParticlePass: a particle's picture, soft where it meets something. A sheet's red is how
// hot a spot is, its green how much it covers, blue and alpha which way it goes until the next picture
layout(location = 0) in vec2 v_at;
layout(location = 1) in vec3 v_rel;
layout(location = 2) flat in vec4 v_body;
layout(location = 3) flat in vec4 v_cool;
layout(location = 4) flat in vec4 v_hot;
layout(location = 5) flat in vec4 v_sheet;
layout(location = 6) flat in vec4 v_look;

layout(location = 0) out vec4 o_color;

#ifndef PARTICLE_PLAIN
#include "visu/bindless.glsl"
#include "visu/material_table.glsl"
#endif
#include "visu/particle_view.glsl"

layout(set = 1, binding = 1) uniform sampler2D u_position;

float dust_hash(vec2 p)
{
    vec3 q = fract(vec3(p.xyx) * 0.1031);
    q += dot(q, q.yzx + 33.33);
    return fract((q.x + q.y) * q.z);
}

float dust(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
        mix(dust_hash(i), dust_hash(i + vec2(1.0, 0.0)), f.x),
        mix(dust_hash(i + vec2(0.0, 1.0)), dust_hash(i + vec2(1.0, 1.0)), f.x),
        f.y
    );
}

#ifndef PARTICLE_PLAIN
vec4 picture(uint tex, float number, vec2 uv, vec2 dx, vec2 dy)
{
    vec2 grid = v_sheet.yz;
    float n = mod(number, grid.x * grid.y);
    vec2 cell = vec2(mod(n, grid.x), floor(n / grid.x));
    return table_sample_grad(tex, MODEL_TABLE_SAMPLER, (cell + clamp(uv, 0.004, 0.996)) / grid, dx, dy);
}

vec2 sheet()
{
    uint tex = materials[uint(v_sheet.x + 0.5)].maps0.x;
    vec2 uv = vec2(v_at.x, -v_at.y) * 0.5 + 0.5;
    vec2 dx = dFdx(uv) / v_sheet.yz;
    vec2 dy = dFdy(uv) / v_sheet.yz;
    float number = floor(v_sheet.w);
    float t = v_sheet.w - number;
    vec4 a = picture(tex, number, uv, dx, dy);
    vec4 b = picture(tex, number + 1.0, uv, dx, dy);
    if (v_look.z > 0.0) {
        // each picture is bent toward the other by how it moves there
        a = picture(tex, number, uv - (a.ba - 0.5) * (2.0 * v_look.z * t), dx, dy);
        b = picture(tex, number + 1.0, uv + (b.ba - 0.5) * (2.0 * v_look.z * (1.0 - t)), dx, dy);
    }
    return mix(a.rg, b.rg, t);
}
#endif

// red how hot, green how much it covers
vec2 shape()
{
#ifndef PARTICLE_PLAIN
    if (v_sheet.x > -0.5) {
        return sheet();
    }
#endif

    float away = length(v_at);
    float ball = max(1.0 - away * away, 0.0);
    ball *= ball;
    float cover = ball;
    if (v_look.y > 0.0) {
        vec2 p = v_at * 1.6 + v_look.w * 91.0;
        float n = dust(p) * 0.6 + dust(p * 2.3 + 7.0) * 0.4;
        cover = ball * smoothstep(v_look.y * 0.75, v_look.y * 0.75 + 0.45, n + ball * 0.5);
    }
    return vec2(ball, cover);
}

void main()
{
    vec2 at = shape();
    vec4 surface = textureLod(u_position, gl_FragCoord.xy * u_target.zw, 0.0);
    float gap = surface.a > 0.5 ? length(surface.xyz) - length(v_rel) : 1e5;
    float soft = clamp(gap / v_look.x, 0.0, 1.0);
    float cover = clamp(at.y * v_body.a * soft, 0.0, 1.0);
    float heat = at.x * at.x;
    vec3 glow = mix(v_cool.rgb, v_hot.rgb, heat) * (at.x * soft);
    if (cover + dot(glow, vec3(1.0)) < 0.002) {
        discard;
    }

    o_color = vec4(v_body.rgb * cover + glow, cover * (1.0 - v_cool.w * at.x));
}
