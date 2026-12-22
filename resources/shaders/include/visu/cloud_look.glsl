/**
 * Where a texel of the clouds looks, the same for the march and its gathering. After `camera.glsl`
 * and `screen.glsl`.
 */
#ifndef VISU_CLOUD_LOOK_GLSL
#define VISU_CLOUD_LOOK_GLSL

/**
 * The way the eye looks through `uv`, without TAA's shift. Turned by the view alone: through the
 * whole inverse the eye's place would cost it a few tenths of a pixel.
 */
vec3 cloud_look(vec2 uv)
{
    vec4 seen = u_inverse_projection * vec4(ndc_from_uv(uv) + u_jitter.xy, 0.5, 1.0);
    return normalize(transpose(mat3(u_view)) * (seen.xyz / seen.w));
}

#endif
