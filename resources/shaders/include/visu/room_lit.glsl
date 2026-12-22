/**
 * The lit picture one room is worked on in (gpu/room_light.comp) and its halvings behind it: rgba
 * halves, without a border. The includer declares `uvec2 room_word(int i)` over the buffer first.
 */
#ifndef VISU_ROOM_LIT_GLSL
#define VISU_ROOM_LIT_GLSL

const int ROOM_HALVINGS = 5;

// the first texel of the picture halved `level` times
int room_lit_at(int level)
{
    int at = 0;
    for (int i = 0; i < level; i++) {
        int size = ROOM_SIZE >> i;
        at += size * size;
    }
    return at;
}

vec4 room_lit(int level, ivec2 p)
{
    int size = ROOM_SIZE >> level;
    p = clamp(p, ivec2(0), ivec2(size - 1));
    uvec2 word = room_word(room_lit_at(level) + p.y * size + p.x);
    return vec4(unpackHalf2x16(word.x), unpackHalf2x16(word.y));
}

vec4 room_lit_smooth(int level, vec2 uv)
{
    vec2 at = uv * float(ROOM_SIZE >> level) - 0.5;
    ivec2 p = ivec2(floor(at));
    vec2 f = at - vec2(p);
    return mix(
        mix(room_lit(level, p), room_lit(level, p + ivec2(1, 0)), f.x),
        mix(room_lit(level, p + ivec2(0, 1)), room_lit(level, p + ivec2(1, 1)), f.x),
        f.y
    );
}

#endif
