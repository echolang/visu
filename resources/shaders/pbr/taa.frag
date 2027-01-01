#version 450

#pragma visu variant bilinear TAA_BILINEAR=1
#pragma visu variant upscale TAA_UPSCALE=1

// TAA's resolve over the lit HDR scene. The frame was rasterised with a sub-pixel jitter; this
// pass blends it with last frame's resolve, reprojected, so the history converges on the
// supersampled image. Per pixel:
//   - the nearest depth of the 3x3 picks whose motion to follow (edges keep their foreground);
//   - the point rebuilt from that depth is projected with this frame's and last frame's
//     unjittered matrices, and their difference is the camera's motion (sky pixels project a
//     direction, so only the rotation moves them); the G-buffer's velocity adds what the
//     geometry itself moved;
//   - the history is read there (a five-tap Catmull-Rom, or bilinear on the low tier) and
//     dropped when it is off screen, saw another surface (its stored distance disagrees) or
//     the eye cut;
//   - it is clipped to the variance box of the current 3x3 in YCoCg, after a reversible
//     compression so a bright texel cannot pull the box (Karis);
//   - the blend weight falls from `history` by `spread` as history and current disagree.
// With `upscale` the scene has fewer pixels than the history. The jitter puts its samples on another
// spot of the output's grid every frame, so a pixel takes the samples round it by how near they fell,
// and a frame counts for as much as its nearest sample hit the pixel.
//
// Alpha carries the pixel's distance from the eye for the next frame's disocclusion test.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 frag_history;

#include "visu/taa_uniforms.glsl"
#include "visu/screen.glsl"

layout(set = 1, binding = 0) uniform sampler2D u_scene;
layout(set = 1, binding = 1) uniform sampler2D u_depth;
layout(set = 1, binding = 2) uniform sampler2D u_history;
layout(set = 1, binding = 3) uniform sampler2D u_velocity;

// distances past this (the sky, the far plane) are stored as it
const float TAA_FAR = 60000.0;

#ifdef TAA_UPSCALE
// how fast a sample loses weight with its distance, in pixels squared, and how much of a frame's usual
// weight one keeps whose nearest sample missed the pixel or hit its middle
const float UPSCALE_FALLOFF = 2.29;
const float UPSCALE_MISS = 0.2;
const float UPSCALE_HIT = 1.4;
#endif

vec3 taa_compress(vec3 c)
{
    return c / (1.0 + max(c.r, max(c.g, c.b)));
}

vec3 taa_expand(vec3 c)
{
    return c / max(1.0 - max(c.r, max(c.g, c.b)), 1e-4);
}

vec3 taa_ycocg(vec3 c)
{
    return vec3(
        0.25 * c.r + 0.5 * c.g + 0.25 * c.b,
        0.5 * c.r - 0.5 * c.b,
        -0.25 * c.r + 0.5 * c.g - 0.25 * c.b
    );
}

vec3 taa_rgb(vec3 c)
{
    float t = c.x - c.z;
    return vec3(t + c.y, c.x + c.z, t - c.y);
}

vec3 taa_fetch(ivec2 px, ivec2 size)
{
    ivec2 at = clamp(px, ivec2(0), size - ivec2(1));
    return taa_ycocg(taa_compress(max(texelFetch(u_scene, at, 0).rgb, vec3(0.0))));
}

// the world point (w 1) or, for the cleared far plane, the view direction (w 0) under uv
vec4 taa_world(vec2 uv, float depth)
{
    vec2 ndc = ndc_from_uv(uv);
    if (depth >= 1.0) {
        vec4 far = u_taa_inverse_projection_view * vec4(ndc, 1.0, 1.0);
        return vec4(far.xyz / far.w - u_taa_eye.xyz, 0.0);
    }
    vec4 world = u_taa_inverse_projection_view * vec4(ndc, depth, 1.0);
    return vec4(world.xyz / world.w, 1.0);
}

vec2 taa_project(mat4 m, vec4 p)
{
    vec4 clip = m * p;
    return uv_from_ndc(clip.xy / max(clip.w, 1e-6));
}

// the history at uv through a five-tap Catmull-Rom (Jimenez): nine taps of the bicubic folded
// into bilinear reads, the four corners dropped
vec3 taa_history(vec2 uv)
{
#ifdef TAA_BILINEAR
    return textureLod(u_history, uv, 0.0).rgb;
#else
    vec2 size = u_taa_metrics.zw;
    vec2 rcp = u_taa_metrics.xy;
    vec2 pos = uv * size;
    vec2 centre = floor(pos - 0.5) + 0.5;
    vec2 f = pos - centre;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2;
    vec2 at0 = (centre - 1.0) * rcp;
    vec2 at3 = (centre + 2.0) * rcp;
    vec2 at12 = (centre + w2 / w12) * rcp;
    vec3 sum = textureLod(u_history, vec2(at12.x, at0.y), 0.0).rgb * (w12.x * w0.y)
        + textureLod(u_history, vec2(at0.x, at12.y), 0.0).rgb * (w0.x * w12.y)
        + textureLod(u_history, at12, 0.0).rgb * (w12.x * w12.y)
        + textureLod(u_history, vec2(at3.x, at12.y), 0.0).rgb * (w3.x * w12.y)
        + textureLod(u_history, vec2(at12.x, at3.y), 0.0).rgb * (w12.x * w3.y);
    float weight = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(sum / weight, vec3(0.0));
#endif
}

// pull q toward the box centre until it lies inside (Playdead)
vec3 taa_clip(vec3 lo, vec3 hi, vec3 q)
{
    vec3 centre = 0.5 * (hi + lo);
    vec3 extent = 0.5 * (hi - lo) + 1e-5;
    vec3 v = q - centre;
    vec3 a = abs(v / extent);
    float m = max(a.x, max(a.y, a.z));
    return m > 1.0 ? centre + v / m : q;
}

void main()
{
#ifdef TAA_UPSCALE
    vec2 uv = gl_FragCoord.xy * u_taa_metrics.xy;
    vec2 source = u_taa_source.xy;
    // where this pixel's middle fell on the scene's grid
    vec2 spot = uv * source + u_taa_source.zw;
    ivec2 size = ivec2(source + 0.5);
    ivec2 px = clamp(ivec2(floor(spot)), ivec2(0), size - ivec2(1));
    vec3 gathered = vec3(0.0);
    float gatheredWeight = 0.0;
#else
    ivec2 size = ivec2(u_taa_metrics.zw + 0.5);
    ivec2 px = clamp(ivec2(gl_FragCoord.xy), ivec2(0), size - ivec2(1));
    vec2 uv = (vec2(px) + 0.5) * u_taa_metrics.xy;
#endif

    // the 3x3: moments for the variance box, the cross for sharpening, the nearest depth
    vec3 centre = taa_fetch(px, size);
    vec3 m1 = vec3(0.0);
    vec3 m2 = vec3(0.0);
    vec3 lo = centre;
    vec3 hi = centre;
    vec3 cross = vec3(0.0);
    float nearest = 2.0;
    float farthest = 0.0;
    ivec2 nearestPx = px;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            ivec2 at = clamp(px + ivec2(x, y), ivec2(0), size - ivec2(1));
            vec3 c = taa_fetch(at, size);
            m1 += c;
            m2 += c * c;
            lo = min(lo, c);
            hi = max(hi, c);
            if (x == 0 || y == 0) {
                cross += c;
            }
#ifdef TAA_UPSCALE
            vec2 off = vec2(px + ivec2(x, y)) + 0.5 - spot;
            float near = exp(-UPSCALE_FALLOFF * dot(off, off));
            gathered += c * near;
            gatheredWeight += near;
#endif
            float d = texelFetch(u_depth, at, 0).r;
            farthest = max(farthest, d);
            if (d < nearest) {
                nearest = d;
                nearestPx = at;
            }
        }
    }
#ifdef TAA_UPSCALE
    vec3 current = gathered / gatheredWeight;
    vec2 miss = (vec2(px) + 0.5 - spot) * u_taa_metrics.zw / source;
    float hit = exp(-UPSCALE_FALLOFF * dot(miss, miss));
    float depth = texelFetch(u_depth, px, 0).r;
    vec4 here = taa_world((vec2(px) + 0.5) / source, depth);
#else
    // the cross held the centre once: four neighbours plus it
    vec3 neighbours = (cross - centre) * 0.25;
    vec3 current = clamp(centre + (centre - neighbours) * u_taa_params.z, lo, hi);

    float depth = texelFetch(u_depth, px, 0).r;
    vec4 here = taa_world(uv, depth);
#endif
    float distance = here.w > 0.5 ? min(length(here.xyz - u_taa_eye.xyz), TAA_FAR) : TAA_FAR;

    vec3 result = current;
    vec2 debugMotion = vec2(0.0);
    vec2 debugObject = vec2(0.0);
    float debugKept = 0.0;
    if (u_taa_eye.w > 0.5) {
#ifdef TAA_UPSCALE
        vec4 follow = taa_world((vec2(nearestPx) + 0.5) / source, nearest);
#else
        vec4 follow = taa_world((vec2(nearestPx) + 0.5) * u_taa_metrics.xy, nearest);
#endif
        vec2 object = texelFetch(u_velocity, nearestPx, 0).rg;
        vec2 motion = taa_project(u_taa_projection_view, follow) - taa_project(u_taa_prev_projection_view, follow) + object;
        vec2 previous = uv - motion;
        debugMotion = motion;
        debugObject = object;
        bool inside = all(greaterThanEqual(previous, vec2(0.0))) && all(lessThanEqual(previous, vec2(1.0)));
        float seen = textureLod(u_history, previous, 0.0).a;
        float expect = here.w > 0.5 ? min(length(here.xyz - u_taa_prev_eye.xyz), TAA_FAR) : TAA_FAR;
        // a surface that moved itself is not where last frame's eye measured it: trust its motion
        bool moved = dot(object, object) > 0.0;
        bool same = moved || abs(seen - expect) <= u_taa_params.w * max(expect, 1.0);
        // a hair or a leaf thinner than a pixel is there in one frame and not in the next: a history that saw
        // anything between the nearest and the farthest around this pixel saw this place
        bool thin = u_taa_debug.y > 0.5;
        if (thin && !same) {
#ifdef TAA_UPSCALE
            vec2 middle = (vec2(px) + 0.5) / source;
#else
            vec2 middle = uv;
#endif
            vec4 first = taa_world(middle, nearest);
            vec4 last = taa_world(middle, farthest);
            float from = first.w > 0.5 ? min(length(first.xyz - u_taa_prev_eye.xyz), TAA_FAR) : TAA_FAR;
            float to = last.w > 0.5 ? min(length(last.xyz - u_taa_prev_eye.xyz), TAA_FAR) : TAA_FAR;
            same = seen >= from * (1.0 - u_taa_params.w) && seen <= to * (1.0 + u_taa_params.w);
        }
        if (inside && same) {
            vec3 mean = m1 / 9.0;
            vec3 sigma = sqrt(max(m2 / 9.0 - mean * mean, vec3(0.0)));
            vec3 boxLo = max(lo, mean - 1.25 * sigma);
            vec3 boxHi = min(hi, mean + 1.25 * sigma);
            vec3 kept = taa_ycocg(taa_compress(taa_history(previous)));
            vec3 history = taa_clip(boxLo, boxHi, kept);
            // disagreement in luma, relative, takes weight back to the current frame
            float diff = abs(current.x - history.x) / max(max(current.x, history.x), 0.2);
            if (thin) {
                // what its neighbours show too is no disagreement, or a hair would stay the dots it is drawn as
                vec3 pulled = abs(kept - history) / (0.5 * (boxHi - boxLo) + 1e-3);
                diff *= min(max(pulled.x, max(pulled.y, pulled.z)), 1.0);
            }
            float trust = 1.0 - diff;
            float weight = u_taa_params.x - u_taa_params.y * (1.0 - trust * trust);
#ifdef TAA_UPSCALE
            weight = 1.0 - (1.0 - weight) * mix(UPSCALE_MISS, UPSCALE_HIT, hit);
#endif
            result = mix(current, history, clamp(weight, 0.0, 0.98));
            debugKept = trust;
        }
    }

    if (u_taa_debug.x > 1.5) {
        frag_history = vec4(1.0 - min(debugKept * 4.0, 1.0), debugKept, 0.0, distance);
        return;
    }
    if (u_taa_debug.x > 0.5) {
        vec2 pixels = abs(debugMotion) * u_taa_metrics.zw;
        float own = length(debugObject * u_taa_metrics.zw);
        frag_history = vec4(pixels.x / 8.0, pixels.y / 8.0, own / 4.0, distance);
        return;
    }

    frag_history = vec4(taa_expand(taa_rgb(result)), distance);
}
