/**
 * What light leaves the surfaces rays met, kept in cells of the world (visu::graphics::LightCache):
 * a hash table by place, size and facing. A ray leaves its number in the cell it hit; the lowest
 * number of a frame speaks for the cell, so it does not matter which came first. `gi_cell_shade.comp`
 * traces that one again and lights what it met, and in the same frame every ray reads its cell.
 *
 * After Binder et al. 2018, "Massively Parallel Path Space Filtering", and the talk on the light of
 * Doom: The Dark Ages, 2025.
 */
#ifndef VISU_GI_CACHE_GLSL
#define VISU_GI_CACHE_GLSL

#define GI_CELLS_KEPT 262144u
#define GI_CELL_TRIES 8u
// cells lit in a frame at most, and how many of them one aims at
#define GI_LIT_MOST 32768u
#define GI_LIT_AIM 20480u

// words of the head: a dispatch by the number of cells to light, that number, one in how many of
// the known cells has its turn, and how many cells were met
#define GI_HEAD_ARGS 0u
#define GI_HEAD_LIST 3u
#define GI_HEAD_TURN 4u
#define GI_HEAD_MET 5u
#define GI_KEYS 16u
#define GI_WHO (GI_KEYS + GI_CELLS_KEPT)
#define GI_LIST (GI_WHO + GI_CELLS_KEPT)

#define GI_NO_CELL 0xFFFFFFFFu
#define GI_RAY_BITS 22u
// the rays of probes count on from here, those of pixels from 0
#define GI_RAY_PROBES 0x300000u

// in the light of a ray that waits for its cell: the cell's number, its sign says so
#define GI_RAY_CELL -1.0

#ifdef GI_CACHE_WRITE
layout(std430, set = 2, binding = 2) buffer GiCellWords {
    uint gi_cell_words[];
};
#endif

// rgb the light that leaves it, a how often it was lit, 0 for never
layout(std430, set = 2, binding = 3)
#ifndef GI_CACHE_LIGHT
readonly
#endif
buffer GiCellLight {
    vec4 gi_cell_light[];
};

#ifdef GI_CACHE_WRITE
// later frames have the lower tag, so the lowest word is the latest frame's lowest ray
uint gi_frame_tag()
{
    return ~uint(gi_noise.x) & 1023u;
}

// metres a cell measures where a surface is `far` from the eye
float gi_cell_size(float far)
{
    return 0.25 * exp2(floor(log2(max(far * 0.1, 1.0))));
}

// x where the search for the cell of `s` begins, y what the cell is known by. `u` spreads the rays over
// the cells round the place, or one would see their edges
uvec2 gi_cell_key(RaySurface s, vec2 u)
{
    float size = gi_cell_size(distance(s.at, gi_eye.xyz));
    vec3 a = abs(s.normal);
    uint face = a.x > a.y && a.x > a.z ? 0u : (a.y > a.z ? 1u : 2u);
    face = face * 2u + (s.normal[face] < 0.0 ? 1u : 0u);
    vec3 side = normalize(cross(a.y < 0.9 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0), s.normal));
    vec3 at = s.at + (side * (u.x - 0.5) + cross(s.normal, side) * (u.y - 0.5) + s.normal * 0.27) * size;
    uint level = uint(floatBitsToInt(size) >> 23) & 31u;
    uvec3 h = gi_hash(uvec3(ivec3(floor(at / size))) + uvec3(level * 8u + face, level * 977u, face * 131u));
    return uvec2(h.x, h.y | 1u);
}

// the light of the cell of `s`, a 0 where there is none or it was never lit
vec4 gi_cell_look(RaySurface s, vec2 u)
{
    uvec2 key = gi_cell_key(s, u);
    for (uint i = 0u; i < GI_CELL_TRIES; i++) {
        uint c = (key.x + i) & (GI_CELLS_KEPT - 1u);
        if (gi_cell_words[GI_KEYS + c] == key.y) {
            return gi_cell_light[c];
        }
    }
    return vec4(0.0);
}

// the cell of `s`, made if there is none, with ray `ray` for its speaker; GI_NO_CELL in a crowd
uint gi_cell(RaySurface s, uint ray, vec2 u)
{
    uvec2 key = gi_cell_key(s, u);
    uint slot = GI_NO_CELL;
    for (uint i = 0u; i < GI_CELL_TRIES; i++) {
        uint c = (key.x + i) & (GI_CELLS_KEPT - 1u);
        uint was = gi_cell_words[GI_KEYS + c];
        if (was == 0u) {
            was = atomicCompSwap(gi_cell_words[GI_KEYS + c], 0u, key.y);
            was = was == 0u ? key.y : was;
        }
        if (was == key.y) {
            slot = c;
            break;
        }
    }
    if (slot == GI_NO_CELL) {
        return slot;
    }

    uint tag = gi_frame_tag();
    uint before = atomicMin(gi_cell_words[GI_WHO + slot], (tag << GI_RAY_BITS) | ray);
    if (before >> GI_RAY_BITS != tag) {
        atomicAdd(gi_cell_words[GI_HEAD_MET], 1u);
        // the first here this frame: is it the cell's turn
        uint turn = max(gi_cell_words[GI_HEAD_TURN], 1u);
        if (gi_cell_light[slot].a < 4.0 || gi_noise.w > 0.3 || (key.y / 2u + uint(gi_noise.x)) % turn == 0u) {
            uint n = atomicAdd(gi_cell_words[GI_HEAD_LIST], 1u);
            if (n < GI_LIT_MOST) {
                gi_cell_words[GI_LIST + n] = slot;
            }
        }
    }
    return slot;
}
#endif

#endif
