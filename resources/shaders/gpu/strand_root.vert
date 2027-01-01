#version 450

#pragma visu variant motion VISU_GBUFFER_MOTION=1

// visu::graphics::HairStrands, a rooted set: every instance is a hair with a record of its own (a beard's).
// It stands on a triangle of the skin and is a cubic in that skin's frame, so it goes wherever pose,
// slider or expression take the three vertices, which the arena holds as they are now. Its length does not stretch.
layout(location = 0) out vec3 v_position;
layout(location = 1) out vec3 v_normal;
layout(location = 2) out vec3 v_along;
layout(location = 3) out vec3 v_side;
// across the hair -1..1, along it 0..1, how open it lies, its own number
layout(location = 4) out vec4 v_strand;
layout(location = 5) flat out uint v_material;
#ifdef VISU_GBUFFER_MOTION
// how far from here it was last frame
layout(location = 6) out vec3 v_previous;
#endif
// what the light all round leaves of it, and how white it is
layout(location = 7) out vec2 v_shade;
// how light it is among its neighbours
layout(location = 8) flat out float v_light;

#extension GL_EXT_nonuniform_qualifier : require
#include "visu/camera.glsl"
#include "visu/skin.glsl"
#include "visu/layer.glsl"
#include "visu/self_shade.glsl"
#include "visu/scene.glsl"
#include "visu/bindless.glsl"
#include "visu/material_table.glsl"

layout(std140, set = 0, binding = 0) uniform StrandDraw {
    mat4 u_model;
    mat4 u_model_before;
    // the model's first word in the arena, words a vertex, the set's first word in the details, hairs
    uvec4 u_from;
    // palette row, last frame's palette row plus one or 0, material, segments of a hair
    uvec4 u_draw;
    // how much wider than it is each hair is drawn; share of a pixel it is wide at least
    vec4 u_shape;
};

layout(std430, set = 2, binding = 0) readonly buffer Words {
    uint words[];
};

layout(std430, set = 2, binding = 1) readonly buffer Detail {
    uint detail[];
};

vec3 word3(uint at)
{
    return vec3(uintBitsToFloat(words[at]), uintBitsToFloat(words[at + 1u]), uintBitsToFloat(words[at + 2u]));
}

mat4 bound(uint at, float base)
{
    uint j = words[at + SCENE_WORD_JOINTS];
    uvec4 joints = uvec4(j & 0xFFu, (j >> 8u) & 0xFFu, (j >> 16u) & 0xFFu, j >> 24u);
    return skin_matrix(joints, unpackUnorm4x8(words[at + SCENE_WORD_WEIGHTS]), base);
}

vec3 place3(uint word)
{
    return vec3(bitfieldExtract(int(word), 0, 10), bitfieldExtract(int(word), 10, 10), bitfieldExtract(int(word), 20, 10)) / 511.0;
}

void main()
{
    uint at = u_from.z + uint(gl_InstanceIndex) * 9u;
    uint w0 = detail[at], w1 = detail[at + 1u], w2 = detail[at + 2u], w6 = detail[at + 6u], w7 = detail[at + 7u], w8 = detail[at + 8u];
    uvec3 corner = u_from.x + (uvec3(w0, w1, w2) & 0xFFFFFu) * u_from.y;
    vec3 share = vec3(float(w0 >> 20u), float(w1 >> 20u), 0.0) / 4095.0;
    share.z = max(1.0 - share.x - share.y, 0.0);
    float number = float(w2 >> 20u) / 4095.0;
    float reach = float(w6 & 0xFFFFu) / 65535.0 * 0.25;
    float thick = float((w6 >> 16u) & 0xFFu) / 255.0;
    thick *= thick * 0.0012;
    // a strip of the beard's body, which lies under the hairs and closes the gaps between them
    bool body = thick > 0.00040;
    // one that stands for several which stick together, and lies on top
    bool crest = !body && thick > 0.000085;
    // all hairs of a lock have this one
    float lock = float(w6 >> 24u) / 255.0;
    // how early it turns white among all, and how long it is
    float silver = float(w7 & 0xFFu) / 255.0;
    float size = float((w7 >> 8u) & 0xFFFFu) / 65535.0 * 0.25;

    ModelMaterial mat = materials[u_draw.z];
    float grey = mat.factors.w;
    // the short growth round a style is as long as its material says, which may be nothing
    bool growth = (w6 >> 24u) == 255u;
    float longer = growth ? mat.uv_scale.z : 1.0;
    float kink = mat.uv_scale.w * (crest ? 0.4 : 1.0);

    vec3 a = word3(corner.x), b = word3(corner.y), c = word3(corner.z);
    vec3 root = a * share.x + b * share.y + c * share.z;
    vec3 n = normalize(word3(corner.x + SCENE_WORD_NORMAL) * share.x + word3(corner.y + SCENE_WORD_NORMAL) * share.y + word3(corner.z + SCENE_WORD_NORMAL) * share.z);
    vec3 t = b - a;
    t = normalize(t - n * dot(t, n) + vec3(1e-9));
    mat3 frame = mat3(t, cross(n, t), n) * (reach * longer);
    vec3 p1 = frame * place3(detail[at + 3u]);
    vec3 p2 = frame * place3(detail[at + 4u]);
    vec3 p3 = frame * place3(detail[at + 5u]);

    float s = float(gl_VertexIndex >> 1) / float(u_draw.w);
    float e = 1.0 - s;
    vec3 offset = p1 * (3.0 * s * e * e) + p2 * (3.0 * s * s * e) + p3 * (s * s * s);
    vec3 way = p1 * (3.0 * e * e) + (p2 - p1) * (6.0 * s * e) + (p3 - p2) * (3.0 * s * s);

    // hair that kinks winds about its way, each by itself, and never so tightly that it only glitters
    vec3 axis = normalize(p3 + n * 1e-6);
    vec3 side0 = normalize(cross(axis, t + frame[1] / max(reach * longer, 1e-6) * (number * 2.0 - 1.0)) + vec3(1e-7));
    vec3 side1 = cross(axis, side0);
    float rate = 0.62831853 * size * longer / (kink * (0.7 + 0.6 * number) + 0.0006);
    float turn = 6.2831853 * number * 17.0 + rate * s;
    float grown = min(s * 3.0, 1.0);
    if (kink > 0.0) {
        offset += (side0 * sin(turn) + side1 * cos(turn)) * (kink * grown);
        way += (side0 * cos(turn) - side1 * sin(turn)) * (kink * grown * rate);
    }
    way = normalize(way + n * 1e-6);
    vec3 position = root + offset;

    float base = float(u_draw.x);
    mat4 skin = bound(corner.x, base) * share.x + bound(corner.y, base) * share.y + bound(corner.z, base) * share.z;
    mat4 model = u_model * skin;
    // from the eye, never from the map's middle: kilometres out a float's step is as wide as a hair is
    vec3 stand = u_model[3].xyz - u_camera_position.xyz;
    vec3 seen_at = mat3(u_model) * (skin * vec4(position, 1.0)).xyz + stand;
    vec3 along = normalize(mat3(model) * way);
    vec3 to_eye = -seen_at;
    float away = length(to_eye);
    vec3 side = normalize(cross(along, to_eye) + vec3(1e-6));
    // a white one is coarser. All end in a point
    // and between the two are those that are only turning
    float turning = 0.02 + 0.55 * grey * (1.0 - grey);
    float white = step(0.005, grey) * smoothstep(-turning, turning, grey * 1.02 - 0.01 - silver);
    thick *= (1.0 + 0.22 * white) * (body ? 1.0 : u_shape.x) * (1.0 - 0.75 * smoothstep(0.45, 1.0, s));
    float pixel = away * 2.0 / (abs(u_projection[1][1]) * u_resolution.y);
    // where frames are gathered (TAA) half a pixel is met by every second one: half as strong, not twice as thick
    float least = any(notEqual(u_jitter.xy, vec2(0.0))) ? u_shape.y * (growth ? 0.8 : 1.0) : 0.85;
    float half_ = max(thick, pixel * least * 0.5 * (1.0 - 0.45 * smoothstep(0.6, 1.0, s)));
    float edge = (gl_VertexIndex & 1) == 0 ? -1.0 : 1.0;
    seen_at += side * (edge * half_);

    v_position = u_camera_position.xyz + seen_at;
    // which way the light gets in to it, past its lock and the others
    vec2 fold = vec2(float((w8 >> 16u) & 0xFFu), float(w8 >> 24u)) / 127.5 - 1.0;
    vec3 faces = vec3(fold, 1.0 - abs(fold.x) - abs(fold.y));
    if (faces.z < 0.0) {
        faces.xy = (1.0 - abs(faces.yx)) * vec2(faces.x < 0.0 ? -1.0 : 1.0, faces.y < 0.0 ? -1.0 : 1.0);
    }
    vec3 skin_way = normalize(mat3(model) * n);
    v_normal = normalize(mat3(model) * (mat3(t, cross(n, t), n) * faces));
    v_along = along;
    v_side = side;
    // at the skin it lies among all the others, its end is out in the open
    // pale hair hands the light on from one to the next, so a grey beard is bright far in and a black one is not
    float pale = max(grey, dot(mat.base_color.rgb, vec3(0.30, 0.59, 0.11)) * 1.6);
    float clear = mix(float(w8 & 0xFFu), float((w8 >> 8u) & 0xFFu), smoothstep(0.1, 0.95, s)) / 255.0;
    float open = mix(mix(0.22, 1.0, smoothstep(0.02, 0.50, clear)), 0.6, max(0.6 * white, 0.4 * min(pale, 1.0)));
    // a lock has a tone of its own and its hairs keep near it
    v_strand = vec4(edge, s, body ? 0.20 : growth ? min(open, 0.12) : open, clamp(0.5 + (lock - 0.5) * 0.35 + (number - 0.5) * (crest ? 0.9 : 0.4) + (crest ? 0.12 : -0.10), 0.0, 1.0));
    // what lies between the crests is their shade
    // from afar no strand is seen by itself, and a beard is as dark as the hair above it
    float afar = smoothstep(0.9, 1.9, pixel / 0.00025);
    v_light = body ? 0.55 : growth ? 0.8 : crest ? mix(0.6, mix(mix(3.0, 0.8, afar), 1.7, min(pale * 3.0, 1.0)), number * number * number) : 0.55;
    v_light *= mix(1.0, 0.6, afar * (1.0 - min(pale * 3.0, 1.0)));
    v_material = u_draw.z;
    vec4 seen = self_shade_unpack(uvec2(words[corner.x + SCENE_WORD_CHANGE], words[corner.x + SCENE_WORD_CHANGE + 1u]), mat3(model), skin_way) * share.x
        + self_shade_unpack(uvec2(words[corner.y + SCENE_WORD_CHANGE], words[corner.y + SCENE_WORD_CHANGE + 1u]), mat3(model), skin_way) * share.y
        + self_shade_unpack(uvec2(words[corner.z + SCENE_WORD_CHANGE], words[corner.z + SCENE_WORD_CHANGE + 1u]), mat3(model), skin_way) * share.z;
    v_shade = vec2(mix(self_shade_skin(seen, skin_way, skin_way).x, 1.0, 0.75 * s) * pow(max(clear, 0.02), mix(1.0, 0.35, min(pale, 1.0))), white);
#ifdef VISU_GBUFFER_MOTION
    float before = u_draw.y != 0u ? float(u_draw.y - 1u) : base;
    mat4 earlier = bound(corner.x, before) * share.x + bound(corner.y, before) * share.y + bound(corner.z, before) * share.z;
    v_previous = mat3(u_model_before) * (earlier * vec4(position, 1.0)).xyz + (u_model_before[3].xyz - u_camera_position.xyz) + side * (edge * half_) - seen_at;
#endif
    seen_at = layer_lift_seen(seen_at, abs(uintBitsToFloat(words[corner.x + SCENE_WORD_TANGENT + 3u])));
    // farther off the skin is drawn with fewer triangles, which lie over the short hairs here and there by as
    // much as a pixel or two: they are drawn that much nearer to the eye
    seen_at -= seen_at / max(away, 1e-4) * min(pixel * 4.0, min(0.005, away * 0.1));
    gl_Position = u_projection_view * vec4(seen_at, 0.0) + vec4(0.0, 0.0, u_projection[3][2], 0.0);
}
