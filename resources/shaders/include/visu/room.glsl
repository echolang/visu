/**
 * The pictures of rooms (visu::graphics::RoomProbes). Each is the whole sphere round an eye laid
 * out as an octahedron with +y up, in the frame of its building. The surfaces a picture shows lie
 * in one buffer, ROOM_SIZE squared a picture. Lit and blurred it is a tile of an atlas: the sharp
 * level on the left, four rougher ones stacked beside it, each with a texel of border that repeats
 * across the seam so the sampler can blend. Sizes match roomprobes.eco.
 */
#ifndef VISU_ROOM_GLSL
#define VISU_ROOM_GLSL

const int ROOM_SIZE = 128;
const int ROOM_LEVELS = 5;
const ivec2 ROOM_TILE = ivec2(192, 128);
const int ROOM_ACROSS = 8;
const vec2 ROOM_ATLAS = vec2(1536.0, 1024.0);
// roughness a level is blurred for
const float ROOM_ROUGH = 0.2;

struct RoomRow
{
    // xyz the eye, the low and the high corner of the room round it: metres from the building's root
    vec4 eye;
    vec4 lo;
    vec4 hi;
};

// d as a point of the unit square
vec2 room_uv(vec3 d)
{
    d /= abs(d.x) + abs(d.y) + abs(d.z);
    vec2 e = d.xz;
    if (d.y < 0.0) {
        e = (1.0 - abs(d.zx)) * vec2(d.x >= 0.0 ? 1.0 : -1.0, d.z >= 0.0 ? 1.0 : -1.0);
    }
    return e * 0.5 + 0.5;
}

// the way back; a point past the edge is the one it meets across the seam
vec3 room_dir(vec2 uv)
{
    vec2 e = uv * 2.0 - 1.0;
    if (abs(e.x) > 1.0) {
        e = vec2(sign(e.x) * 2.0 - e.x, -e.y);
    }
    if (abs(e.y) > 1.0) {
        e = vec2(-e.x, sign(e.y) * 2.0 - e.y);
    }
    vec3 d = vec3(e.x, 1.0 - abs(e.x) - abs(e.y), e.y);
    float under = max(-d.y, 0.0);
    d.x += d.x >= 0.0 ? -under : under;
    d.z += d.z >= 0.0 ? -under : under;
    return normalize(d);
}

int room_level_size(int level)
{
    return ROOM_SIZE >> level;
}

// where a level starts in its tile
ivec2 room_level_at(int level)
{
    return level == 0 ? ivec2(0) : ivec2(ROOM_SIZE, ROOM_SIZE - (ROOM_SIZE >> (level - 1)));
}

ivec2 room_tile_at(int tile)
{
    return ivec2(tile % ROOM_ACROSS, tile / ROOM_ACROSS) * ROOM_TILE;
}

// where uv of a level lies in the atlas, 0 to 1
vec2 room_atlas_uv(int tile, int level, vec2 uv)
{
    float size = float(room_level_size(level));
    return (vec2(room_tile_at(tile) + room_level_at(level)) + 1.0 + uv * (size - 2.0)) / ROOM_ATLAS;
}

#endif
