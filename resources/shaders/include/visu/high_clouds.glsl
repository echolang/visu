/**
 * Thin clouds of ice far over the others (visu::graphics::Clouds.high): one look into the streaks the
 * clouds' map holds in b, where the ray meets their height. No march and no shadow: they only bleach
 * the blue, and glow round the light behind them. The includer has the fog's uniforms.
 */
#ifndef VISU_HIGH_CLOUDS_GLSL
#define VISU_HIGH_CLOUDS_GLSL

layout(std140, set = 0, binding = 0) uniform HighCloudUniforms {
    // xy metres the wind has carried them, z one over the tile's side, w metres they hang over the eye
    vec4 u_high_place;
    // rgb the light that falls on them, w the share of the sky they stand in
    vec4 u_high_light;
    // rgb what the sky sends them, w the planet's radius
    vec4 u_high_sky;
    // xyz towards that light
    vec4 u_high_to;
};

layout(set = 1, binding = 3) uniform sampler2D u_high_map;

vec3 high_clouds(vec3 color, vec3 dir)
{
    if (u_high_light.w <= 0.0 || dir.y <= 0.0) {
        return color;
    }
    // where the ray meets a shell round the planet, so they sink to the horizon
    float r = u_high_sky.w;
    float b = r * dir.y;
    float far = u_high_place.w * (2.0 * r + u_high_place.w) / (b + sqrt(b * b + u_high_place.w * (2.0 * r + u_high_place.w)));
    vec2 at = (u_camera_position.xz + dir.xz * far - u_high_place.xy) * u_high_place.z;
    // a wide look for where they are, a close one for their threads
    float wide = textureLod(u_high_map, at, 0.0).b;
    float fine = textureLod(u_high_map, at * 3.0 + vec2(0.37, 0.11), 0.0).b;
    float c = u_high_light.w;
    float thick = clamp((wide * 0.72 + fine * 0.28 - (0.92 - 0.74 * c)) * 1.9, 0.0, 1.0);
    // seen flat they are deeper, and far off they are lost in the haze
    float opacity = (1.0 - exp(-thick * 0.95 / max(dir.y, 0.22))) * smoothstep(0.015, 0.16, dir.y);
    float mu = dot(dir, u_high_to.xyz);
    float phase = 0.075 + 0.35 * phase_hg(0.72, mu) + 0.03 * phase_hg(0.97, mu);
    vec3 light = u_high_light.rgb * phase + u_high_sky.rgb;
    return mix(color, light, opacity);
}

#endif
