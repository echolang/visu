#version 450

#pragma visu variant motion VISU_GBUFFER_MOTION=1

// visu::graphics::HairStrands: hairs grown between the edges of a skinned model's hair cards. A
// lock is a card: rows of two vertices, left and right, which the arena already holds shaped and
// bound to the joints. Every instance is one hair of one lock: it runs from the root row to the tip
// row, smoothed across them, at its own place between the edges. Nothing is stored for a hair.
layout(location = 0) out vec3 v_position;
layout(location = 1) out vec3 v_normal;
layout(location = 2) out vec3 v_along;
layout(location = 3) out vec3 v_side;
// across the hair -1..1, along it 0..1, how light it is, its own number
layout(location = 4) out vec4 v_strand;
layout(location = 5) flat out uint v_material;
#ifdef VISU_GBUFFER_MOTION
layout(location = 6) out vec3 v_previous;
#endif
// the strands over this one toward the open (visu/self_shade.glsl)
layout(location = 7) out float v_over;

#include "visu/camera.glsl"
#include "visu/skin.glsl"
#include "visu/layer.glsl"
#include "visu/self_shade.glsl"
#include "visu/scene.glsl"

layout(std140, set = 0, binding = 0) uniform StrandDraw {
    mat4 u_model;
    mat4 u_model_before;
    // the model's first word in the arena, words a vertex, the set's first word in the details, locks
    uvec4 u_from;
    // palette row, last frame's palette row plus one or 0, material, segments of a hair
    uvec4 u_draw;
    // metres: the radius, how far hairs stand off their card, how far they wander; share of a pixel
    vec4 u_shape;
};

layout(std430, set = 2, binding = 0) readonly buffer Words {
    uint words[];
};

layout(std430, set = 2, binding = 1) readonly buffer Detail {
    uint detail[];
};

float number(uint seed)
{
    seed = (seed ^ 61u) ^ (seed >> 16u);
    seed *= 9u;
    seed = seed ^ (seed >> 4u);
    seed *= 0x27d4eb2du;
    seed = seed ^ (seed >> 15u);
    return float(seed & 0xFFFFFFu) / 16777216.0;
}

vec3 word3(uint at)
{
    return vec3(uintBitsToFloat(words[at]), uintBitsToFloat(words[at + 1u]), uintBitsToFloat(words[at + 2u]));
}

uint vertex_at(uint rows, int k, uint side)
{
    return u_from.x + detail[rows + uint(k) * 2u + side] * u_from.y;
}

vec4 spline(float t)
{
    float t2 = t * t;
    float t3 = t2 * t;
    return 0.5 * vec4(-t3 + 2.0 * t2 - t, 3.0 * t3 - 5.0 * t2 + 2.0, -3.0 * t3 + 4.0 * t2 + t, t3 - t2);
}

vec4 slope(float t)
{
    float t2 = t * t;
    return 0.5 * vec4(-3.0 * t2 + 4.0 * t - 1.0, 9.0 * t2 - 10.0 * t, -9.0 * t2 + 8.0 * t + 1.0, 3.0 * t2 - 2.0 * t);
}

mat4 bound(uint at, float base)
{
    uint j = words[at + SCENE_WORD_JOINTS];
    uvec4 joints = uvec4(j & 0xFFu, (j >> 8u) & 0xFFu, (j >> 16u) & 0xFFu, j >> 24u);
    return skin_matrix(joints, unpackUnorm4x8(words[at + SCENE_WORD_WEIGHTS]), base);
}

void main()
{
    uint hair = uint(gl_InstanceIndex);
    uint lock = hair % u_from.w;
    uint own = hair / u_from.w;
    uint seed = lock * 1009u + own * 9176u + 17u;
    uint head = detail[u_from.z + lock];
    uint rows = u_from.z + (head >> 6u);
    int last = int(head & 63u) - 1;

    float a = number(seed);
    float b = number(seed + 1u);
    float c = number(seed + 2u);
    float d = number(seed + 3u);

    // not all of one length, and one in twenty goes its own way
    float stray = step(0.94, d);
    float along = float(gl_VertexIndex >> 1) / float(u_draw.w);
    // nor do they leave the skin in a row: a hair starts up to a centimetre and a bit along its lock
    vec3 root = word3(vertex_at(rows, 0, 0u));
    float whole = length(word3(vertex_at(rows, last, 0u)) - root) + length(word3(vertex_at(rows, last / 2, 0u)) - root);
    // a beard's hairs are too short to lie in wisps or to wander
    float lengthy = smoothstep(0.018, 0.060, whole);
    float late = number(seed + 4u);
    float from = late * late * min(0.30, 0.020 / max(whole, 0.001));
    float s = mix(from, mix(1.0, 0.80, a * a), along);
    float at = s * float(last);
    int k = min(int(at), last - 1);
    float t = at - float(k);
    ivec4 row = clamp(ivec4(k - 1, k, k + 1, k + 2), ivec4(0), ivec4(last));
    vec4 w = spline(t);
    vec4 dw = slope(t);

    vec3 l = vec3(0.0), r = vec3(0.0), dl = vec3(0.0), dr = vec3(0.0);
    for (int i = 0; i < 4; i++) {
        vec3 left = word3(vertex_at(rows, row[i], 0u));
        vec3 right = word3(vertex_at(rows, row[i], 1u));
        l += left * w[i];
        r += right * w[i];
        dl += left * dw[i];
        dr += right * dw[i];
    }

    // hairs of a lock draw together in wisps toward its tip
    // a card gathers at its root, a head does not: there hairs stand as wide as the lock will be
    float place = 0.5 + (b - 0.5) * mix(2.9, 1.24, smoothstep(0.0, 0.26, s));
    float wisp = (floor(b * 3.0) + 0.5) / 3.0 + (number(lock * 31u + uint(b * 3.0)) - 0.5) * 0.2;
    place = mix(place, wisp, 0.55 * lengthy * smoothstep(0.35, 1.0, s) * (1.0 - stray));
    vec3 position = mix(l, r, place);
    vec3 way = mix(dl, dr, place);

    uint v0 = vertex_at(rows, k, 0u);
    uint v1 = vertex_at(rows, k + 1, 0u);
    uint r0 = vertex_at(rows, k, 1u);
    uint r1 = vertex_at(rows, k + 1, 1u);
    vec3 nl = mix(word3(v0 + SCENE_WORD_NORMAL), word3(v1 + SCENE_WORD_NORMAL), t);
    vec3 nr = mix(word3(r0 + SCENE_WORD_NORMAL), word3(r1 + SCENE_WORD_NORMAL), t);
    vec3 n = normalize(mix(nl, nr, clamp(place, 0.0, 1.0)));

    way = normalize(way + n * 1e-5);
    vec3 across = normalize(cross(way, n) + vec3(1e-6));
    float grown = min(s * 5.0, 1.0);
    // the card is a flat thing: the lock is round, so its middle stands highest
    float round_ = 1.0 - 4.0 * (b - 0.5) * (b - 0.5);
    float height = mix(0.35, 1.0, lengthy) * (c - 0.45) * (0.5 + 0.5 * round_) * u_shape.y * (1.0 + 1.6 * stray * s);
    float turn = 6.2831853 * d;
    // a stray leaves the lock and stands off it, some millimetres at its end
    height += stray * s * s * mix(0.0015, 0.009, lengthy) * (0.3 + a);
    vec2 wander = vec2(sin(s * (5.0 + 9.0 * a) + turn), cos(s * (4.0 + 8.0 * c) + turn * 1.7)) * u_shape.z * (0.35 + 3.0 * stray * s) * grown * mix(0.45, 1.0, lengthy);
    position += n * (height * grown + wander.x * 0.6) + across * wander.y;

    // a lock that swings has other joints in every row, so a hair takes both ends' of its piece
    uint near = b < 0.5 ? v0 : r0;
    uint next = b < 0.5 ? v1 : r1;
    mat4 skin = bound(near, float(u_draw.x)) * (1.0 - t) + bound(next, float(u_draw.x)) * t;
    mat4 model = u_model * skin;
    // from the eye, as in strand_root.vert
    vec3 seen_at = mat3(u_model) * (skin * vec4(position, 1.0)).xyz + (u_model[3].xyz - u_camera_position.xyz);
    vec3 along_world = normalize(mat3(model) * way);
    vec3 to_eye = -seen_at;
    float away = length(to_eye);
    vec3 side = normalize(cross(along_world, to_eye) + vec3(1e-6));
    // never thinner than its share of a pixel, or it breaks into dots
    float pixel = away * 2.0 / (u_projection[1][1] * u_resolution.y);
    float thick = u_shape.x * (0.75 + 0.5 * a) * (1.0 - 0.7 * smoothstep(0.6, 1.0, along));
    // but one by itself against the sky, and the end of any, may: where frames are gathered (TAA) a hair
    // half a pixel wide is met by every second one, and comes out half as strong instead of twice as thick
    float alone = any(notEqual(u_jitter.xy, vec2(0.0))) ? max(stray, smoothstep(0.65, 1.0, along)) : 0.0;
    float half_ = max(thick, abs(pixel) * u_shape.w * mix(0.62, 1.0, lengthy) * mix(1.0, 0.42, alone) * 0.5);
    // a hair comes out of the skin as a point: a row of blunt ends would read as teeth
    half_ *= mix(1.0, mix(0.12, 1.0, smoothstep(0.0, 0.011, (s - from) * whole)), lengthy);
    float edge = (gl_VertexIndex & 1) == 0 ? -1.0 : 1.0;
    seen_at += side * (edge * half_);

    v_position = u_camera_position.xyz + seen_at;
    v_normal = normalize(mat3(model) * n);
    v_along = along_world;
    vec4 shade0 = self_shade_unpack(uvec2(words[near + SCENE_WORD_CHANGE], words[near + SCENE_WORD_CHANGE + 1u]), mat3(model), v_normal);
    vec4 shade1 = self_shade_unpack(uvec2(words[next + SCENE_WORD_CHANGE], words[next + SCENE_WORD_CHANGE + 1u]), mat3(model), v_normal);
    v_over = self_shade_strands(mix(shade0, shade1, t), v_normal);
    v_side = side;
    // what lies deep in the lock is darker, and so is a root among its neighbours
    float own_lock = number(lock * 31u + 7u) - 0.5;
    float open = clamp(0.38 + (c - 0.45) * 0.24 + (d - 0.5) * 0.06 + own_lock * 0.17, 0.08, 0.62);
    // and lie too thin to shade each other as a head of hair does
    open = mix(0.42 + (c - 0.5) * 0.30, open, lengthy);
    v_strand = vec4(edge, s, open, fract(a * 7.0 + d));
    v_material = u_draw.z;
#ifdef VISU_GBUFFER_MOTION
    float before = u_draw.y != 0u ? float(u_draw.y - 1u) : float(u_draw.x);
    v_previous = mat3(u_model_before) * ((bound(near, before) * (1.0 - t) + bound(next, before) * t) * vec4(position, 1.0)).xyz + (u_model_before[3].xyz - u_camera_position.xyz) + side * (edge * half_) - seen_at;
#endif
    // over the clothes it hangs on, as its card is; a hair faces every way
    float layers = mix(abs(uintBitsToFloat(words[v0 + SCENE_WORD_TANGENT + 3u])), abs(uintBitsToFloat(words[v1 + SCENE_WORD_TANGENT + 3u])), t);
    seen_at = layer_lift_seen(seen_at, layers);
    gl_Position = u_projection_view * vec4(seen_at, 0.0) + vec4(0.0, 0.0, u_projection[3][2], 0.0);
}
