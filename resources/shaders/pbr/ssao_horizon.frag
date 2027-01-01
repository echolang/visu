#version 450

// Horizon-based ambient occlusion: per pixel a few slices through the eye direction, in each the
// highest thing on either side, and the share of the cosine lobe left between the two (Jimenez et
// al., "Practical Realtime Strategies for Accurate Indirect Occlusion"). r the occlusion, g the
// view depth, which the edge-aware blur weighs by. Same uniforms and inputs as ssao.frag.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec2 frag_ao;

#include "visu/camera.glsl"
#include "visu/screen.glsl"

#define SSAO_MAX_SAMPLES 64

layout(std140, set = 0, binding = 0) uniform SsaoUniforms {
    // radius, bias ratio, strength, sample count
    vec4 u_params;
    // target width, height, noise scale x, noise scale y
    vec4 u_screen;
    vec4 u_samples[SSAO_MAX_SAMPLES];
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 3) uniform sampler2D gbuffer_id;
layout(set = 1, binding = 4) uniform sampler2D gbuffer_albedo;

#include "visu/gbuffer_id.glsl"

const float PI = 3.14159265;
const float HALF_PI = 1.57079633;
// the least a crease keeps of its ambient light
const float DARKEST = 0.22;

// the cosine of the highest thing met along `dir`, from `low`, the surface's own horizon
float horizon(vec3 P, vec3 V, vec2 dir, float reach, float low, int steps, float jitter)
{
    float best = low;
    for (int i = 0; i < steps; i++) {
        float t = (float(i) + jitter) / float(steps);
        // closer together near the surface, never on the pixel itself
        vec2 uv = v_uv + dir * (t * t * reach + 1.3) / u_screen.xy;
        if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
            break;
        }
        vec4 hit = texture(gbuffer_position, uv);
        if (hit.a < 0.5) {
            continue;
        }
        vec3 d = mat3(u_view) * hit.xyz - P;
        float far = length(d);
        // what stands past the radius fades out instead of hanging a halo on the wall behind
        float weight = clamp(2.5 - 2.5 * far / u_params.x, 0.0, 1.0);
        float found = mix(low, dot(d, V) / max(far, 1e-5), weight);
        // most samples end here, before the second read
        if (found <= best) {
            continue;
        }
        if (gbuffer_id_soft_ao(gbuffer_id_decode(texture(gbuffer_id, uv).r))) {
            found = max(best, mix(low, found, 0.15));
        }
        best = found;
    }
    return best;
}

// light that comes back off a pale surface lifts its creases, a dark one keeps them
float returned(float ao, float albedo)
{
    float a = 2.0404 * albedo - 0.3324;
    float b = -4.7951 * albedo + 0.6417;
    float c = 2.7552 * albedo + 0.6903;
    return max(ao, ((ao * a + b) * ao + c) * ao);
}

void main()
{
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        frag_ao = vec2(1.0, 65000.0);
        return;
    }

    vec3 P = mat3(u_view) * position.xyz;
    float depth = -P.z;
    frag_ao = vec2(1.0, depth);
    float radius = u_params.x;
    // the position's own steps (rgba16f), as in ssao.frag: past the radius there is nothing to read
    float quant = length(P) * (1.0 / 256.0);
    float fade = 1.0 - smoothstep(0.4, 1.0, max(u_params.y * radius, quant) / max(radius, 1e-5));
    // the radius in pixels of this target
    float reach = radius * u_projection[1][1] * 0.5 * u_screen.y / max(depth, 1e-3);
    fade *= clamp((reach - 1.5) * 0.5, 0.0, 1.0);
    if (fade <= 0.0) {
        return;
    }
    reach = min(reach, 0.25 * u_screen.y);

    vec3 V = normalize(-P);
    vec3 N = normalize(mat3(u_view) * texture(gbuffer_normal, v_uv).xyz);
    // a smoothed normal may look away from the eye, on a rim or the back of a cloth: nothing would be
    // open over it, and the pixel black
    N = normalize(N + V * max(0.12 - dot(N, V), 0.0));
    // a hair toward the eye, so a flat wall does not find itself
    P *= 0.998;

    int samples = int(u_params.w);
    int slices = samples <= 16 ? 1 : (samples <= 24 ? 2 : 3);
    int steps = samples <= 24 ? 4 : (samples <= 48 ? 6 : 8);
    // sixteen turns over 4 x 4 pixels, which the blur's period takes out again
    uvec2 cell = uvec2(gl_FragCoord.xy) & 3u;
    float turn = (float(((cell.x + cell.y) & 3u) * 4u + (cell.x & 3u)) + 0.5) / 16.0;
    float jitter = 0.25 * float((cell.y - cell.x) & 3u) + 0.125;

    float sum = 0.0;
    for (int i = 0; i < slices; i++) {
        float phi = (float(i) + turn) * PI / float(slices);
        vec3 dir = vec3(cos(phi), sin(phi), 0.0);
        vec3 across = dir - V * dot(dir, V);
        vec3 axis = normalize(cross(across, V));
        vec3 inSlice = N - axis * dot(N, axis);
        float size = length(inSlice);
        float cosine = clamp(dot(inSlice, V) / max(size, 1e-5), 0.0, 1.0);
        float n = sign(dot(across, inSlice)) * acos(cosine);

        // the uv grows downward
        vec2 along = vec2(dir.x, -dir.y);
        float right = horizon(P, V, along, reach, cos(n + HALF_PI), steps, jitter);
        float left = horizon(P, V, -along, reach, cos(n - HALF_PI), steps, jitter);
        float h0 = -acos(clamp(left, -1.0, 1.0));
        float h1 = acos(clamp(right, -1.0, 1.0));
        sum += size * 0.25 * (2.0 * cosine + 2.0 * (h0 + h1) * sin(n) - cos(2.0 * h0 - n) - cos(2.0 * h1 - n));
    }

    float ao = clamp(sum / float(slices), 0.0, 1.0);
    if (gbuffer_id_soft_ao(gbuffer_id_decode(texture(gbuffer_id, v_uv).r))) {
        ao = mix(1.0, ao, 0.35);
    }
    ao = pow(ao, u_params.z);
    ao = returned(ao, dot(texture(gbuffer_albedo, v_uv).rgb, vec3(0.2126, 0.7152, 0.0722)));
    // the inside of a collar is two fingers from a neck and still not black: light goes round more than once
    frag_ao.x = mix(1.0, clamp(ao, DARKEST, 1.0), fade);
}
