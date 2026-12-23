/**
 * Leaves moving on their twigs: a few centimetres, on top of the lean of the whole plant. Waves over
 * the model that are wider than a card, so one moves as a piece and its neighbour a little later.
 * `time` is the place in a round of the wind (0..1); every wave is a whole number of cycles in it.
 */
#ifndef VISU_LEAF_FLUTTER_GLSL
#define VISU_LEAF_FLUTTER_GLSL

// seconds in a round (Wind WIND_ROUND)
#define WIND_ROUND 64.0

// `p` the vertex in the model's frame, `root` where it stands, `most` metres, `open` how open the leaf
// lies in its crown (0..1)
vec3 leaf_flutter(vec3 p, vec3 root, float most, float open, float time)
{
    float own = dot(root.xz, vec2(1.7, 2.9));
    float turn = time * 6.28318530718;
    float slow = sin(turn * 71.0 + dot(p, vec3(2.1, 1.3, 1.7)) + own);
    float quick = sin(turn * 139.0 + dot(p, vec3(-3.1, 4.3, 3.7)) + own * 1.3);
    float up = sin(turn * 97.0 + dot(p, vec3(2.9, -1.9, 3.3)) + own * 0.7);
    vec3 way = vec3(slow * 0.7 + quick * 0.3, up * 0.6, slow * 0.35 - quick * 0.5);
    return way * (most * mix(0.25, 1.0, open));
}

#endif
