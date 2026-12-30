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
#include "visu/screen.glsl"

layout(set = 1, binding = 0) uniform sampler2D people_rest;
layout(set = 1, binding = 1) uniform sampler2D people_skin;
layout(set = 1, binding = 2) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_albedo;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_depth;

layout(std140, set = 0, binding = 0) uniform Scatter {
    // xyz Burley's d of each colour, metres; w the turn of the taps this frame
    vec4 u_spread;
    // the same for light, medium and dark skin; w of the first 1 for the new model, of the second
    // 1 to show the light without the skin's colour
    vec4 u_tones[3];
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

// from the eye to what is seen at `uv`: the G-buffer's places are half floats, a millimetre a step
// at arm's length and as coarse as the light spreads
vec3 place(vec2 uv)
{
    vec4 there = u_inverse_projection * vec4(ndc_from_uv(uv), textureLod(gbuffer_depth, uv, 0.0).r, 1.0);
    return there.xyz / there.w;
}

/**
 * How far light spreads in skin of this colour: less far the more pigment is in its way (fitted to
 * 45 people, arXiv 2611.14451, its three examples). At which brightness each holds is ours.
 */
vec3 tone_spread(vec3 albedo)
{
    float bright = dot(albedo, vec3(0.2126, 0.7152, 0.0722));
    vec3 d = mix(u_tones[2].xyz, u_tones[1].xyz, smoothstep(0.05, 0.20, bright));
    return mix(d, u_tones[0].xyz, smoothstep(0.20, 0.40, bright));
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

    vec3 albedo = max(texture(gbuffer_albedo, v_uv).rgb, vec3(0.0));
    bool fresh = u_tones[0].w > 0.5;
    vec3 d = fresh ? tone_spread(albedo) : u_spread.xyz;
    vec3 at = fresh ? place(v_uv) : texture(gbuffer_position, v_uv).xyz;
    float depth = max(-(fresh ? at : mat3(u_view) * at).z, 0.05);
    // uv a metre covers at this depth
    vec2 metre = vec2(u_projection[0][0], abs(u_projection[1][1])) * 0.5 / depth;
    vec3 sum = here.rgb;
    vec3 weight = vec3(1.0);
    // nothing to spread once it all falls into one pixel
    if (d.x * 8.0 * metre.y * u_resolution.y > 1.0) {
        float turn = u_spread.w + 6.2831853 * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
        sum = here.rgb * 0.02;
        weight = vec3(0.02);
        for (int i = 0; i < TAPS; i++) {
            // as many taps in every ring as red light comes back through it
            float r = burley_radius((float(i) + 0.5) / float(TAPS)) * d.x;
            float a = float(i) * GOLDEN + turn;
            vec2 uv = v_uv + vec2(cos(a), sin(a)) * r * metre;
            vec4 light = textureLod(people_skin, uv, 0.0);
            vec3 to = (fresh ? place(uv) : textureLod(gbuffer_position, uv, 0.0).xyz) - at;
            vec3 w = burley(max(length(to), r), d) / burley(r, d.xxx) * light.a + 1e-7;
            sum += light.rgb * w;
            weight += w;
        }
    }

    vec3 dye = u_tones[1].w > 0.5 ? vec3(0.4) : fresh ? albedo : sqrt(albedo);
    fragment_color = vec4(rest.rgb + sum / weight * dye, 1.0);
}
