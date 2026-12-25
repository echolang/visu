#version 450

/**
 * Light spreads under skin: most of it a millimetre, a little of the red a centimetre (Burley's
 * curve: a sharp peak keeps the pores, a long tail softens the shadows). Each pixel gathers the
 * light that fell on the skin round it, by the distance over the surface and not over the screen,
 * so nothing bleeds from a nose to the cheek behind it. Hair and eyes pass through. Writes over the
 * light pass's own version of these pixels (visu::graphics::PeopleScatterPass).
 */
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D people_rest;
layout(set = 1, binding = 1) uniform sampler2D people_skin;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_albedo;

layout(std140, set = 0, binding = 0) uniform Scatter {
    // xyz Burley's d of each colour, metres; w the turn of the taps this frame
    vec4 u_spread;
};

const int TAPS = 20;
const float GOLDEN = 2.39996323;

// the light of a ring `r` out, without the constant all colours share
vec3 burley(float r, vec3 d)
{
    return (exp(-r / d) + exp(-r / (3.0 * d))) / d;
}

// the radius, in d, that a share `u` of the light comes back within (Golubev's inverse)
float burley_radius(float u)
{
    u = 1.0 - u;
    float g = 1.0 + 4.0 * u * (2.0 * u + sqrt(1.0 + 4.0 * u * u));
    float n = pow(g, -1.0 / 3.0);
    float p = g * n * n;
    return 3.0 * log((1.0 + p + n) / (4.0 * u));
}

void main()
{
    vec4 rest = texture(people_rest, v_uv);
    if (rest.a < 0.5) {
        discard;
    }

    vec4 here = texture(people_skin, v_uv);
    if (here.a < 0.5) {
        fragment_color = vec4(rest.rgb, 1.0);
        return;
    }

    vec3 at = texture(gbuffer_position, v_uv).xyz;
    float depth = max(-(mat3(u_view) * at).z, 0.05);
    // uv a metre covers at this depth
    vec2 metre = vec2(u_projection[0][0], abs(u_projection[1][1])) * 0.5 / depth;
    vec3 sum = here.rgb;
    vec3 weight = vec3(1.0);
    // nothing to spread once it all falls into one pixel
    if (u_spread.x * 8.0 * metre.y * u_resolution.y > 1.0) {
        float turn = u_spread.w + 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        sum = here.rgb * 0.02;
        weight = vec3(0.02);
        for (int i = 0; i < TAPS; i++) {
            // as many taps in every ring as red light comes back through it
            float r = burley_radius((float(i) + 0.5) / float(TAPS)) * u_spread.x;
            float a = float(i) * GOLDEN + turn;
            vec2 uv = v_uv + vec2(cos(a), sin(a)) * r * metre;
            vec4 light = textureLod(people_skin, uv, 0.0);
            vec3 to = textureLod(gbuffer_position, uv, 0.0).xyz - at;
            vec3 w = burley(max(length(to), r), u_spread.xyz) / burley(r, u_spread.xxx) * light.a + 1e-7;
            sum += light.rgb * w;
            weight += w;
        }
    }

    vec3 root = sqrt(max(texture(gbuffer_albedo, v_uv).rgb, vec3(0.0)));
    fragment_color = vec4(rest.rgb + sum / weight * root, 1.0);
}
