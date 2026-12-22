/**
 * Last frame's light in one texture (visu::graphics::ScreenReflections): half the frame's size on
 * the left, five halvings of that stacked on its right.
 */
#ifndef VISU_SCREEN_LEVELS_GLSL
#define VISU_SCREEN_LEVELS_GLSL

const int SCREEN_LEVELS = 6;

ivec2 screen_level_size(ivec2 full, int level)
{
    for (int i = 0; i < level; i++) {
        full = (full + 1) / 2;
    }
    return full;
}

ivec2 screen_level_at(ivec2 full, int level)
{
    ivec2 at = ivec2(0);
    if (level > 0) {
        at.x = full.x;
    }
    for (int i = 1; i < level; i++) {
        at.y += screen_level_size(full, i).y;
    }
    return at;
}

#endif
