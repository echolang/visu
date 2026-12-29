#version 450

// visu::graphics::FallPass: the resolved frame, with the rain or the snow that is too far off for drops
// of their own as two sheets hung round the eye
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_color;

#include "visu/fall.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_scene;
layout(set = 1, binding = 1) uniform sampler2D u_position;
layout(set = 1, binding = 2) uniform sampler2D u_shelter_map;

float sheet_noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    uvec2 u = uvec2(ivec2(i) + 32768);
    float a = fall_hash(u.x + u.y * 65536u).x;
    float b = fall_hash(u.x + 1u + u.y * 65536u).x;
    float c = fall_hash(u.x + (u.y + 1u) * 65536u).x;
    float d = fall_hash(u.x + 1u + (u.y + 1u) * 65536u).x;
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// one sheet `metres` off along `dir`, for something that far or farther
float sheet(vec3 dir, float metres, float behind)
{
    float flat_length = max(length(dir.xz), 0.05);
    vec2 at = vec2(atan(dir.x, dir.z) * metres, dir.y / flat_length * metres);
    float fell = u_ambient.w;
    float slant = length(u_velocity.xz) / max(-u_velocity.y, 1.0) * 0.25;
    at.x += at.y * slant;
    float rain = 0.0;
    if (u_look.z > 0.0) {
        vec2 p = vec2(at.x * 9.0, (at.y + fell * 9.0) * 0.5);
        rain = pow(sheet_noise(p) * sheet_noise(p * vec2(2.3, 1.7) + 17.0), 1.4) * u_look.z * 0.55;
        // curtains of it, thicker here and thinner there
        rain *= 0.4 + 1.2 * sheet_noise(vec2(at.x * 0.09 + fell * 0.12, at.y * 0.02));
    }
    float snow = 0.0;
    if (u_look.w > 0.0) {
        vec2 p = vec2(at.x + sin(fell * 0.4 + at.y * 0.2) * 0.6, at.y + fell * 1.2) * 2.2;
        snow = smoothstep(0.72, 0.95, sheet_noise(p) * (0.6 + 0.5 * sheet_noise(p * 0.21))) * u_look.w * 0.7;
    }
    return (rain + snow) * smoothstep(metres * 0.7, metres * 3.0, behind) * smoothstep(0.0, 0.25, flat_length);
}

void main()
{
    vec4 scene = textureLod(u_scene, v_uv, 0.0);
    vec4 position = textureLod(u_position, v_uv, 0.0);
    vec2 ndc = ndc_from_uv(v_uv);
    vec4 far = u_inverse_projection_view * vec4(ndc, 1.0, 1.0);
    vec3 dir = normalize(far.xyz / far.w - u_camera_position.xyz);
    float behind = position.a > 0.5 ? length(position.xyz) : 1e4;
    // under a roof one looks out from beneath it: the sheets hang farther off than any porch
    float cover = sheet(dir, 34.0, behind) * 0.3 + sheet(dir, 75.0, behind) * 0.3;
    cover = min(cover, 0.6);
    o_color = vec4(mix(scene.rgb, fall_daylight(dir), cover), scene.a);
}
