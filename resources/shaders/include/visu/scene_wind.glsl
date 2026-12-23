/**
 * How an instance of the GPU scene leans in the wind: what its flags say of its sway, faded out with
 * the distance from the play eye so far rows cost no lookup. Every kernel that places a row asks here,
 * so the views agree. The includer includes visu/scene.glsl and binds the wind (visu/wind.glsl).
 */
#ifndef VISU_SCENE_WIND_GLSL
#define VISU_SCENE_WIND_GLSL

#include "visu/wind.glsl"

// Wind WIND_FADE_FROM / WIND_FADE_TO
#define SCENE_SWAY_FROM 250.0
#define SCENE_SWAY_TO 400.0

// the sway left of a row `dist` metres from the play eye, 0 when it stands still
float scene_sway_at(uint flags, float dist)
{
    if (u_wind.z <= 0.0 || dist >= SCENE_SWAY_TO) {
        return 0.0;
    }
    return scene_sway(flags) * (1.0 - smoothstep(SCENE_SWAY_FROM, SCENE_SWAY_TO, dist));
}

float scene_swings(uint flags)
{
    return float((flags >> SCENE_SWING_SHIFT) & 0xFFu);
}

// the lean of the row at `pose`, this frame
vec2 scene_lean_of(ScenePose pose, uint flags, float dist)
{
    float sway = scene_sway_at(flags, dist);
    if (sway <= 0.0) {
        return vec2(0.0);
    }

    vec2 root = vec2(pose.r0.w, pose.r2.w);
    return wind_lean(root, sway, scene_swings(flags), wind_gust(root), u_wind_before.z);
}

#endif
