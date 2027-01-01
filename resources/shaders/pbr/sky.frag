#version 450

// the clouds gathered at a reduced size (clouds_resolve.frag) over the main view's sky
#pragma visu variant clouds VISU_CLOUDS=1
// the water mirror's: the layer as a stack of flat sheets, read from its shadow map
#pragma visu variant cloudsheet VISU_CLOUD_SHEET=1
// the same two under a sky with high clouds, or one the low ones close (visu::graphics::SkyVeil)
#pragma visu variant clouds_veiled VISU_CLOUDS=1 VISU_SKY_VEIL=1
#pragma visu variant cloudsheet_veiled VISU_CLOUD_SHEET=1 VISU_SKY_VEIL=1

layout(location = 0) in vec3 v_direction;
layout(location = 0) out vec4 frag_color;

#include "visu/camera.glsl"
#define VISU_FOG_SKY_ONLY
#define VISU_FOG_RAYS
#include "visu/fog.glsl"

#include "visu/sky_view.glsl"
layout(set = 1, binding = 1) uniform sampler2DArray u_sky_view;

#ifdef VISU_CLOUDS
layout(set = 1, binding = 2) uniform sampler2D u_clouds;
#endif
#if defined(VISU_CLOUDS) && defined(VISU_SKY_VEIL)
#include "visu/high_clouds.glsl"
#endif
#ifdef VISU_CLOUD_SHEET
layout(set = 1, binding = 2) uniform sampler2D u_cloud_shadow;
layout(std140, set = 0, binding = 0) uniform CloudSheetUniforms {
    // xy the shadow map's shift, z one over its side, w the lowest sheet's height
    vec4 u_sheet_place;
    // rgb a cloud lit through, w metres after which the sheet is gone
    vec4 u_sheet_bright;
    // rgb a cloud in its own shade, w metres from the lowest sheet to the top of the layer
    vec4 u_sheet_dark;
};
#endif

void main()
{
    vec3 dir = normalize(v_direction);
    vec3 color = min(sky_radiance_lut(dir, u_sky_view), vec3(65504.0));
#if defined(VISU_CLOUDS) && defined(VISU_SKY_VEIL)
    color = high_clouds(color, dir);
#endif
    color = fog_apply_sky_rays(color, dir, gl_FragCoord.xy * u_resolution.zw);
#ifdef VISU_CLOUDS
    // a texel with only land round it says -1; none of those lies beside a sky pixel
    vec4 cloud = max(texture(u_clouds, gl_FragCoord.xy * u_resolution.zw), vec4(0.0));
    color = color * (1.0 - min(cloud.a, 1.0)) + cloud.rgb;
#endif
#ifdef VISU_CLOUD_SHEET
    if (dir.y > 0.01) {
        // the thicker a cloud, the higher it stands; the nearest sheet is the lowest
        vec3 sent = vec3(0.0);
        float seen = 1.0;
        for (int i = 0; i < 20; i++) {
            float h = (float(i) + 0.5) * 0.05;
            float far = (u_sheet_place.w + u_sheet_dark.w * h - u_camera_position.y) / dir.y;
            vec2 at = u_camera_position.xz + dir.xz * far;
            float tall = textureLod(u_cloud_shadow, at * u_sheet_place.z + u_sheet_place.xy, 0.0).b;
            // no sheet hides much alone, so none of them shows as one
            float depth = clamp((tall - h) * 9.0, 0.0, 1.0);
            float hides = depth * 0.4 * (1.0 - smoothstep(0.3, 1.0, far / u_sheet_bright.w));
            float lit = clamp(h * 1.3 + 0.5 * (1.0 - depth), 0.0, 1.0);
            sent += mix(u_sheet_dark.rgb, u_sheet_bright.rgb, lit) * hides * seen;
            seen *= 1.0 - hides;
        }
        color = color * seen + sent;
    }
#endif
    frag_color = vec4(color, 1.0);
}
