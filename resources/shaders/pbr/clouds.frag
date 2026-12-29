#version 450

// The clouds behind the scene, marched for one texel in four of the history each frame: rgb what
// they send to the eye, a how much of the sky they hide. The air in front of them is already in rgb.
// A texel with land all round it is not marched and says so with a = -1.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/screen.glsl"
#include "visu/cloud_look.glsl"
#include "visu/cloud_noise.glsl"
#include "visu/phase.glsl"
#define VISU_CLOUD_SLOT 0
#define VISU_CLOUD_MAP_SLOT 0
#define VISU_CLOUD_SHAPE_SLOT 1
#define VISU_CLOUD_DETAIL_SLOT 2
#include "visu/clouds.glsl"
#define VISU_AERIAL_SLOT 14
#include "visu/fog.glsl"

layout(set = 1, binding = 3) uniform sampler2D gbuffer_position;

// metres along `dir` to the shell `up` metres over the ground, from the eye under it
float shell(vec3 dir, float up)
{
    float r = u_cloud_above.w;
    float eye = u_cloud_eye.y;
    float b = (r + eye) * dir.y;
    float c = (up - eye) * (2.0 * r + up + eye);
    // the near root without subtracting two large numbers
    return c / (b + sqrt(b * b + c));
}

// the density between `at` and the light, in metres of full density
float toward_light(vec3 at, float h, int steps, float noise)
{
    vec3 to = u_cloud_to_light.xyz;
    float sum = 0.0;
    float from = 0.0;
    float wide = u_cloud_layer.y * 0.06;
    for (int i = 0; i < steps; i++) {
        // somewhere in its stretch, or a cloud's shade on itself would end in terraces
        float t = from + wide * noise;
        vec3 p = at + to * t;
        float hp = h + to.y * t / u_cloud_layer.y;
        if (hp > 1.0) {
            break;
        }
        vec2 place = cloud_place(p.xz);
        if (place.x > 0.0) {
            sum += cloud_density(cloud_depth(p, hp, place, 1.0), hp) * wide;
        }
        from += wide;
        wide *= 1.9;
    }
    return sum;
}

// true when nothing but land is drawn round this texel
bool covered()
{
    vec2 reach = u_cloud_size.zw;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 uv = clamp(v_uv + vec2(x, y) / reach, vec2(0.0), vec2(1.0));
            if (textureLod(gbuffer_position, uv, 0.0).a < 0.5) {
                return false;
            }
        }
    }
    return true;
}

void main()
{
    if (covered()) {
        fragment_color = vec4(0.0, 0.0, 0.0, -1.0);
        return;
    }

    fragment_color = vec4(0.0);
    vec2 texel = floor(gl_FragCoord.xy) * 2.0 + u_cloud_march.zw + 0.5;
    vec2 uv = texel / u_cloud_size.xy;
    vec3 dir = cloud_look(uv);
    if (dir.y <= 0.0) {
        return;
    }

    float base = u_cloud_layer.x;
    float near = shell(dir, base);
    float end = shell(dir, base + u_cloud_layer.y);
    if (near > u_cloud_below.w) {
        return;
    }
    int steps = int(u_cloud_march.x);
    // short steps in a cloud, twice as long between them, all of them longer far away
    float dt = max((end - near) / float(steps), u_cloud_layer.y * 2.2 / float(steps) + near * 0.004);
    dt = min(dt, u_cloud_layer.y * 6.0 / float(steps) + near * 0.006);
    // no pattern in it: ordered noise lines up into a comb along a cloud's flat side
    float noise = fract(float(cloud_hash(uvec3(texel, 7u)).x >> 8u) / 16777216.0 + u_cloud_eye.w);
    float radius = u_cloud_above.w + u_cloud_eye.y;

    float mu = dot(dir, u_cloud_to_light.xyz);
    float g = u_cloud_to_light.w;
    // each round of scattering is wider and weaker and reaches deeper; two lobes, the second back
    vec3 phase = vec3(
        mix(phase_hg(g, mu), phase_hg(-0.3, mu), 0.3),
        0.55 * mix(phase_hg(g * 0.5, mu), phase_hg(-0.15, mu), 0.3),
        0.30 * phase_hg(g * 0.2, mu)
    );
    int light_steps = int(u_cloud_march.y);
    float seen = 1.0;
    vec3 sent = vec3(0.0);
    float reach = 0.0;
    float weight = 0.0;
    // a texel far away covers many of the volume's
    float lod = clamp(log2(near / 6000.0), 0.0, 3.0);

    float t = near + noise * dt;
    for (int i = 0; i < steps && t < end; i++, t += dt) {
        vec3 at = u_cloud_eye.xyz + dir * t;
        // the ground falls away under a long ray
        at.y += (t * t * (1.0 - dir.y * dir.y)) / (2.0 * radius);
        float h = (at.y - base) / u_cloud_layer.y;
        vec2 place = cloud_place(at.xz);
        if (place.x <= 0.0) {
            t += dt;
            continue;
        }
        float depth_in = cloud_depth(at, h, place, lod);
        if (depth_in <= 0.0) {
            continue;
        }
        float density = cloud_density(depth_in - cloud_fray(at, h, lod), h);
        if (density <= 0.001) {
            continue;
        }

        float depth = toward_light(at, h, light_steps, fract(noise * 7.0 + float(i) * 0.618)) * u_cloud_shape.x;
        vec3 rounds = exp(-depth * vec3(1.0, 0.33, 0.07));
        // little light has gathered yet just under a surface seen along the light
        float powder = 1.0 - exp(-density * 6.0 - depth * 2.0);
        float direct = dot(rounds, phase) * mix(1.0, powder, 0.5 - 0.5 * mu);
        // little of the sky is seen from deep between the lumps
        float open = 0.55 + 0.45 * exp(-5.0 * depth_in);
        vec3 around = open * mix(u_cloud_below.rgb, u_cloud_above.rgb, clamp(0.15 + h * 0.95, 0.0, 1.0));
        // where a closed sheet hangs deeper it is darker below: all the shape an overcast sky has
        around *= 1.0 + u_cloud_wind.w * (0.42 - 0.95 * place.y);
        vec3 light = u_cloud_light.rgb * (direct * u_cloud_light.w) + around;

        float pass = exp(-density * u_cloud_shape.x * dt);
        float share = seen * (1.0 - pass);
        sent += light * share;
        reach += t * share;
        weight += share;
        seen *= pass;
        if (seen < 0.01) {
            seen = 0.0;
            break;
        }
    }

    if (weight <= 1e-4) {
        return;
    }
    float opacity = 1.0 - seen;
    float dist = reach / weight;
    vec3 color = fog_apply(sent / weight, dir * dist);
    if (u_cloud_wind.w > 0.0) {
        // under a closed sheet the haze is thick and near: the far air lies behind it, or it turns brown
        vec3 behind = aerial_apply(sent / weight, dir, dist);
        color = mix(color, fog_height(behind, dir, dist, 1.0, 1.0, vec3(0.0)), min(u_cloud_wind.w * 4.0, 1.0));
    }
    opacity *= 1.0 - smoothstep(u_cloud_below.w * 0.55, u_cloud_below.w, dist);
    fragment_color = vec4(min(color, vec3(65504.0)) * opacity, opacity);
}
