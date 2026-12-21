#version 450

// visu::graphics::EnclosurePass: the frame's occlusion with the share of the outdoor light that
// reaches the pixel beside it. r the screen-space occlusion as it was, g the share for the
// diffuse ambient (toward the normal), b for the specular (toward the reflection). 1 outside
// every enclosure.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

struct EnclosureView
{
    // xyz the building's root, w the volume's slot
    vec4 root;
    // the inverse of its turn
    vec4 turn;
    // xyz the volume's corner from the root in metres, w the eye's response (`Enclosures.response`)
    vec4 corner;
    // xyz the region's first probe and its end
    vec4 first;
    vec4 end;
};

layout(std140, set = 0, binding = 0) uniform EnclosureViews {
    EnclosureView u_volumes[8];
    // x how many, yz a voxel's width and height in metres
    vec4 u_count;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D ssao;

layout(std430, set = 2, binding = 0) readonly buffer EnclosureBlocks {
    uint u_blocks[];
};

layout(std430, set = 2, binding = 1) readonly buffer EnclosureShown {
    uvec4 u_shown[];
};

uint enclosure_word(uint i)
{
    return u_blocks[i];
}

#include "visu/enclosure.glsl"

vec3 turned(vec4 q, vec3 v)
{
    return v + 2.0 * cross(q.xyz, cross(q.xyz, v) + q.w * v);
}

// the light on a face toward `d` from the shares along +x +y +z and -x -y -z
float toward(vec3 up, vec3 down, vec3 d)
{
    return dot(d * d, mix(down, up, greaterThan(d, vec3(0.0))));
}

vec2 volume_light(EnclosureView v, vec3 world, vec3 N, vec3 R)
{
    vec3 local = turned(v.turn, world - v.root.xyz);
    vec3 x = (local - v.corner.xyz) / u_count.yzy;
    vec3 lo = v.first.xyz * float(ENCLOSURE_STEP);
    vec3 hi = v.end.xyz * float(ENCLOSURE_STEP);
    // it fades out to the sides and above; below lies the ground, which has no open air to meet
    vec3 inside = min(x - lo, hi - x);
    float edge = min(min(inside.x, inside.z), hi.y - x.y);
    if (min(edge, x.y - lo.y) <= 0.0) {
        return vec2(1.0);
    }

    uint slot = uint(v.root.w);
    vec3 n = turned(v.turn, N);
    vec3 r = turned(v.turn, R);
    // off the surface, out of the voxels it stands in
    vec3 q = x + n * 1.1;
    for (int i = 0; i < 3 && enclosure_solid(ivec3(floor(q)), slot); i++) {
        q += n;
    }
    vec3 g = q / float(ENCLOSURE_STEP) - 0.5;
    ivec3 base = ivec3(floor(g));
    vec3 f = g - vec3(base);

    // the flags alone first: indexing the probes in registers costs more than reading them twice
    uint valid = 0u;
    uvec3 open = uvec3(0u);
    uint first = enclosure_probe(base, slot);
    uvec3 stride = uvec3(1u, uint(ENCLOSURE_PROBES.x), uint(ENCLOSURE_PROBES.x * ENCLOSURE_PROBES.y));
    bvec3 from = greaterThanEqual(base, ivec3(v.first.xyz));
    bvec3 to = lessThan(base + 1, ivec3(v.end.xyz));
    bool whole = all(from) && all(to);
    for (uint i = 0u; i < 8u; i++) {
        uvec3 o = uvec3(i & 1u, (i >> 1u) & 1u, i >> 2u);
        ivec3 p = base + ivec3(o);
        if (!whole && (any(lessThan(p, ivec3(v.first.xyz))) || any(greaterThanEqual(p, ivec3(v.end.xyz))))) {
            continue;
        }
        uint w = u_shown[first + o.x * stride.x + o.y * stride.y + o.z * stride.z].w;
        valid |= (w & 1u) << i;
        open |= ((uvec3(w) >> uvec3(1u, 2u, 3u)) & 1u) << i;
    }

    // the nearest probe the surface sees, then what is linked to it without a wall between
    uint near = (f.x > 0.5 ? 1u : 0u) | (f.y > 0.5 ? 2u : 0u) | (f.z > 0.5 ? 4u : 0u);
    vec3 off = abs(f - 0.5);
    uvec3 axis = uvec3(1u, 2u, 4u);
    if (off.y < off.x) { off.xy = off.yx; axis.xy = axis.yx; }
    if (off.z < off.y) { off.yz = off.zy; axis.yz = axis.zy; }
    if (off.y < off.x) { off.xy = off.yx; axis.xy = axis.yx; }
    uint seen = 0u;
    for (uint k = 0u; k < 8u; k++) {
        uint flip = ((k & 1u) != 0u ? axis.x : 0u) | ((k & 2u) != 0u ? axis.y : 0u) | ((k & 4u) != 0u ? axis.z : 0u);
        uint c = near ^ flip;
        if ((valid & (1u << c)) == 0u) {
            continue;
        }
        ivec3 p = base + ivec3(c & 1u, (c >> 1u) & 1u, c >> 2u);
        if (enclosure_clear(q, enclosure_probe_at(p), slot)) {
            seen = 1u << c;
            break;
        }
    }
    // one that sees none, deep in a joint, takes the darkest: never the light behind a wall
    bool blind = seen == 0u;
    if (blind) {
        seen = valid;
    }
    open &= uvec3(0x55u, 0x33u, 0x0Fu);
    for (int k = 0; k < 3; k++) {
        seen |= (((seen & open.x) << 1u) | ((seen >> 1u) & open.x)) & valid;
        seen |= (((seen & open.y) << 2u) | ((seen >> 2u) & open.y)) & valid;
        seen |= (((seen & open.z) << 4u) | ((seen >> 4u) & open.z)) & valid;
    }

    vec3 up = vec3(blind ? 1.0 : 0.0);
    vec3 down = up;
    float total = 0.0;
    for (uint i = 0u; i < 8u; i++) {
        if ((seen & (1u << i)) == 0u) {
            continue;
        }
        uvec3 o = uvec3(i & 1u, (i >> 1u) & 1u, i >> 2u);
        uvec4 probe = u_shown[first + o.x * stride.x + o.y * stride.y + o.z * stride.z];
        vec2 px = unpackHalf2x16(probe.x);
        vec2 py = unpackHalf2x16(probe.y);
        vec2 pz = unpackHalf2x16(probe.z);
        vec3 pu = vec3(px.x, py.x, pz.x);
        vec3 pd = vec3(px.y, py.y, pz.y);
        if (blind) {
            up = min(up, pu);
            down = min(down, pd);
            total = 1.0;
            continue;
        }
        vec3 t = mix(1.0 - f, f, vec3(o));
        // never quite zero, so a surface that only sees its far corners still reads them
        float w = t.x * t.y * t.z + 1e-4;
        up += w * pu;
        down += w * pd;
        total += w;
    }
    // no probe at all: solid all round
    vec2 light = total > 0.0 ? vec2(toward(up, down, n), toward(up, down, r)) / total : vec2(0.0);
    light = pow(light, vec2(v.corner.w));
    return mix(vec2(1.0), light, smoothstep(0.0, 8.0, edge));
}

void main()
{
    float ao = texture(ssao, v_uv).r;
    fragment_color = vec4(ao, 1.0, 1.0, 1.0);
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        return;
    }
    vec3 N = normalize(texture(gbuffer_normal, v_uv).xyz);
    vec3 R = reflect(normalize(position.xyz), N);
    vec3 world = position.xyz + u_camera_position.xyz;
    vec2 light = vec2(1.0);
    for (int i = 0; i < int(u_count.x); i++) {
        light = min(light, volume_light(u_volumes[i], world, N, R));
    }
    fragment_color.gb = light;
}
