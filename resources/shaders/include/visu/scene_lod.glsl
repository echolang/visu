/**
 * How a row of the GPU scene goes from one level to the next without a pop. One word a row says
 * which level it shows, which one it comes from and how far it has come; for `GpuScene.lodFade`
 * seconds the camera draws both, and each pixel takes one of them (visu/dissolve.glsl). Every
 * other view takes the one that fills most of the pixels.
 *
 * `scene_lod_next` is a pure step from last frame's word: a word already stepped this frame comes
 * back as it is, so any view, in any order, before or after the word was written, gets the same.
 */
#ifndef VISU_SCENE_LOD_GLSL
#define VISU_SCENE_LOD_GLSL

#include "visu/scene.glsl"

// the word: the level it shows in bits 0..2, the one it comes from in 3..5, how far it has come in
// 6..15, the frame it was stepped in (1..65535) in 16..31
#define SCENE_LOD_GONE 7u
#define SCENE_LOD_WHOLE 1023u
// share of a switch distance the eye has to pass it by before the level changes
#define SCENE_LOD_MARGIN 0.03

// what a fading pair, item and draw record carry of it, 0 for a row that shows whole: how far the
// new level has come (0..255), and whether this is the new one
#define SCENE_FADE_ON 0x200u
#define SCENE_FADE_NEW 0x100u
// where a pair and an item keep it, over the view, and a draw record, over the material
#define SCENE_FADE_VIEW_SHIFT 8u
#define SCENE_FADE_MATERIAL_SHIFT 16u
#define SCENE_VIEW_MASK 0xFFu
#define SCENE_MATERIAL_MASK 0xFFFFu
// share of its depth the new level stands nearer, four steps of a 32 bit depth
#define SCENE_FADE_NUDGE 2.4e-7

uint scene_lod_word(uint shows, uint from, uint come, uint frame)
{
    return shows | (from << 3u) | (come << 6u) | (frame << 16u);
}

// the level for `dist`, or none past the model's cull distance
uint scene_lod_want(SceneModel m, float dist, float rowScale, float lodScale)
{
    if (m.bias.y > 0.0 && dist > m.bias.y && rowScale >= 0.0) {
        return SCENE_LOD_GONE;
    }
    return scene_lod_pick(m, dist, rowScale, lodScale);
}

// `step`: x the share of a fade a frame takes (0: levels switch hard), y the metres the eye moved
// this frame over the share of the distance a fade may take, so a fast eye fades faster and a jump
// is over at once
uint scene_lod_next(uint was, SceneModel m, float dist, float rowScale, float lodScale, vec4 step, uint frame)
{
    if (step.x <= 0.0) {
        uint plain = scene_lod_want(m, dist, rowScale, lodScale);
        return scene_lod_word(plain, plain, SCENE_LOD_WHOLE, frame);
    }

    uint seen = was >> 16u;
    if (seen == frame) {
        return was;
    }

    uint want = scene_lod_want(m, dist, rowScale, lodScale);
    uint before = frame == 1u ? 65535u : frame - 1u;
    if (seen != before) {
        return scene_lod_word(want, want, SCENE_LOD_WHOLE, frame);
    }

    uint shows = was & 7u;
    uint from = (was >> 3u) & 7u;
    uint come = (was >> 6u) & 1023u;
    uint more = max(uint(clamp(max(step.x, step.y / max(dist, 1.0)), 0.0, 1.0) * 1023.0 + 0.5), 1u);
    if (come < SCENE_LOD_WHOLE) {
        if (want == from) {
            from = shows;
            shows = want;
            come = SCENE_LOD_WHOLE - come;
        }
        come = min(come + more, SCENE_LOD_WHOLE);
    } else if (want != shows
        && scene_lod_want(m, dist * (1.0 - SCENE_LOD_MARGIN), rowScale, lodScale) != shows
        && scene_lod_want(m, dist * (1.0 + SCENE_LOD_MARGIN), rowScale, lodScale) != shows) {
        from = shows;
        shows = want;
        come = min(more, SCENE_LOD_WHOLE);
    }
    return scene_lod_word(shows, from, come, frame);
}

bool scene_lod_fading(uint word)
{
    return ((word >> 6u) & 1023u) < SCENE_LOD_WHOLE;
}

// whether the new level fills most of the pixels
bool scene_lod_past_half(uint word)
{
    return ((word >> 6u) & 1023u) * 2u >= SCENE_LOD_WHOLE;
}

// the one level a view without a dissolve draws, SCENE_LOD_GONE for none
uint scene_lod_settled(uint word)
{
    return scene_lod_past_half(word) ? word & 7u : (word >> 3u) & 7u;
}

// the first and end run of a level, empty for none
uvec2 scene_lod_runs(SceneModel m, uint level)
{
    if (level >= m.head.x) {
        return uvec2(0u);
    }
    return uvec2(scene_lod_start(m, level), scene_lod_start(m, level + 1u));
}

uint scene_fade_tag(uint word, bool fresh)
{
    return SCENE_FADE_ON | (fresh ? SCENE_FADE_NEW : 0u) | (((word >> 6u) & 1023u) >> 2u);
}

#endif
