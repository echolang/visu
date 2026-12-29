/**
 * The share of the outdoor light that reaches a surface inside the buildings in view
 * (visu::graphics::Enclosures), for every pass that shades by it. The includer defines the slots:
 * the views' uniform (VISU_ENCLOSURE_VIEWS_SLOT), the occupancy and the probes in storage
 * (VISU_ENCLOSURE_BLOCKS_SLOT, VISU_ENCLOSURE_SHOWN_SLOT). With VISU_ENCLOSURE_GLOW_SLOT too,
 * `enclosure_light` leaves the light that bounces inside them in `g_glow` (visu/enclosure_glow.glsl).
 * With VISU_ENCLOSURE_ROOMS_SLOT and VISU_ENCLOSURE_ATLAS_SLOT on top it leaves what a surface of
 * `g_gloss` reflects of the room it stands in in `g_room` (visu/room.glsl).
 */
#ifndef VISU_ENCLOSURE_LIGHT_GLSL
#define VISU_ENCLOSURE_LIGHT_GLSL

struct EnclosureView
{
    // xyz the building's root, w the volume's slot
    vec4 root;
    // the inverse of its turn
    vec4 turn;
    // xyz the volume's corner from the root in metres, w the eye's response (`Enclosures.response`)
    vec4 corner;
    // xyz the region's first probe and its end; w of the first 1 when the bounced light is there,
    // of the end 1 when the pictures of its rooms are
    vec4 first;
    vec4 end;
};

layout(std140, set = 0, binding = VISU_ENCLOSURE_VIEWS_SLOT) uniform EnclosureViews {
    EnclosureView u_volumes[8];
    // x how many, yz a voxel's width and height in metres
    vec4 u_count;
#ifdef VISU_ENCLOSURE_REACH
    // x metres round the eye whose diffuse light is traced, y metres over which that fades out
    vec4 u_reach;
#endif
};

layout(std430, set = 2, binding = VISU_ENCLOSURE_BLOCKS_SLOT) readonly buffer EnclosureBlocks {
    uint u_blocks[];
};

layout(std430, set = 2, binding = VISU_ENCLOSURE_SHOWN_SLOT) readonly buffer EnclosureShown {
    uvec4 u_shown[];
};

uint enclosure_word(uint i)
{
    return u_blocks[i];
}

#include "visu/enclosure.glsl"

#ifdef VISU_ENCLOSURE_GLOW_SLOT
#include "visu/enclosure_glow.glsl"

layout(std430, set = 2, binding = VISU_ENCLOSURE_GLOW_SLOT) readonly buffer EnclosureGlow {
    uint u_glow[];
};

// the mean radiance that arrives toward N and toward R, over every enclosure
vec3 g_glow[2] = vec3[2](vec3(0.0), vec3(0.0));

// a probe's light on a face toward `d`
vec3 glow_toward(uint probe, vec3 d)
{
    uint word = probe * ENCLOSURE_FACES;
    vec3 w = d * d;
    return glow_unpack(u_glow[word + (d.x > 0.0 ? 0u : 3u)]) * w.x
        + glow_unpack(u_glow[word + (d.y > 0.0 ? 1u : 4u)]) * w.y
        + glow_unpack(u_glow[word + (d.z > 0.0 ? 2u : 5u)]) * w.z;
}
#endif

#ifdef VISU_ENCLOSURE_ROOMS_SLOT
#include "visu/room.glsl"

layout(std430, set = 2, binding = VISU_ENCLOSURE_ROOMS_SLOT) readonly buffer Rooms {
    RoomRow u_rooms[];
};

layout(set = 1, binding = VISU_ENCLOSURE_ATLAS_SLOT) uniform sampler2D u_room_atlas;

// how rough the surface is; past ROOM_ROUGHEST the probes' broad light says as much
const float ROOM_ROUGHEST = 0.8;
float g_gloss = 1.0;

// rgb what the room gives off toward R, a the share of the sky behind it, and how much of the
// surface has a picture to read
vec4 g_room = vec4(0.0);
float g_room_share = 0.0;

// picture `id` toward `r` from `p`, both in the building's frame: the ray meets the box of the
// room, and the eye looks at that point
vec4 room_toward(uint id, vec3 p, vec3 r)
{
    RoomRow room = u_rooms[id - 1u];
    vec3 inv = 1.0 / mix(max(r, vec3(1e-4)), min(r, vec3(-1e-4)), lessThan(r, vec3(0.0)));
    vec3 far = max((room.lo.xyz - p) * inv, (room.hi.xyz - p) * inv);
    vec3 d = p + r * max(min(far.x, min(far.y, far.z)), 0.3) - room.eye.xyz;
    vec2 uv = room_uv(d);
    float level = clamp(g_gloss / ROOM_ROUGH, 0.0, float(ROOM_LEVELS - 1));
    int k = min(int(level), ROOM_LEVELS - 2);
    int tile = int(id) - 1;
    return mix(
        textureLod(u_room_atlas, room_atlas_uv(tile, k, uv), 0.0),
        textureLod(u_room_atlas, room_atlas_uv(tile, k + 1, uv), 0.0),
        level - float(k)
    );
}
#endif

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
    // still in something: beside a wall that stands on this one. The eye is in the room, so toward it
    if (enclosure_solid(ivec3(floor(q)), slot)) {
        vec3 aside = n * dot(r, n) - r;
        aside /= max(length(aside), 0.05);
        q = x + n * 1.1;
        for (int i = 0; i < 3 && enclosure_solid(ivec3(floor(q)), slot); i++) {
            q += aside;
        }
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
#ifdef VISU_ENCLOSURE_GLOW_SLOT
    vec3 glowN = vec3(0.0);
    vec3 glowR = vec3(0.0);
#endif
#ifdef VISU_ENCLOSURE_ROOMS_SLOT
    // the two pictures the probes round it name most, so one room passes into the next
    uvec2 rooms = uvec2(0u);
    vec2 named = vec2(0.0);
#endif
    for (uint i = 0u; i < 8u; i++) {
        if ((seen & (1u << i)) == 0u) {
            continue;
        }
        uvec3 o = uvec3(i & 1u, (i >> 1u) & 1u, i >> 2u);
        uvec4 probe = u_shown[first + o.x * stride.x + o.y * stride.y + o.z * stride.z];
#ifdef VISU_ENCLOSURE_GLOW_SLOT
        if (!blind && v.first.w > 0.5) {
            vec3 k = mix(1.0 - f, f, vec3(o));
            float share = k.x * k.y * k.z + 1e-4;
            uint from = first + o.x * stride.x + o.y * stride.y + o.z * stride.z;
            glowN += share * glow_toward(from, n);
            glowR += share * glow_toward(from, r);
        }
#endif
#ifdef VISU_ENCLOSURE_ROOMS_SLOT
        uint id = probe.w >> 8u;
        if (id != 0u && !blind) {
            vec3 k = mix(1.0 - f, f, vec3(o));
            float share = k.x * k.y * k.z + 1e-4;
            if (rooms.x == 0u || rooms.x == id) {
                rooms.x = id;
                named.x += share;
            } else if (rooms.y == 0u || rooms.y == id) {
                rooms.y = id;
                named.y += share;
            }
        }
#endif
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
#ifdef VISU_ENCLOSURE_GLOW_SLOT
    if (total > 0.0) {
        float share = smoothstep(0.0, 8.0, edge) / total;
        g_glow[0] += glowN * share;
        g_glow[1] += glowR * share;
    }
#endif
#ifdef VISU_ENCLOSURE_ROOMS_SLOT
    if (v.end.w > 0.5 && rooms.x != 0u && g_gloss < ROOM_ROUGHEST) {
        vec4 look = room_toward(rooms.x, local, r) * named.x;
        if (rooms.y != 0u) {
            look += room_toward(rooms.y, local, r) * named.y;
        }
        look /= named.x + named.y;
        look.a = pow(clamp(look.a, 0.0, 1.0), v.corner.w);
        g_room = look;
        g_room_share = smoothstep(0.0, 8.0, edge);
    }
#endif
    return mix(vec2(1.0), light, smoothstep(0.0, 8.0, edge));
}

// the share at `world` for the diffuse ambient (toward N) and the specular (toward R); 1 outside
// every enclosure
vec2 enclosure_light(vec3 world, vec3 N, vec3 R)
{
    vec2 light = vec2(1.0);
    for (int i = 0; i < int(u_count.x); i++) {
        light = min(light, volume_light(u_volumes[i], world, N, R));
    }
    return light;
}

#endif
