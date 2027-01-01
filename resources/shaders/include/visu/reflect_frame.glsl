/**
 * What the kernels of visu::graphics::ReflectionRays share. Mirrors ReflectFrame.
 */
#ifndef VISU_REFLECT_FRAME_GLSL
#define VISU_REFLECT_FRAME_GLSL

layout(std140, set = 0, binding = 0) uniform ReflectFrame {
    // this frame's projection-view, and that of the light the screen kept
    mat4 u_now;
    mat4 u_kept;
    // that of the history
    mat4 u_before;
    // from the screen back into the world, seen from the eye
    mat4 u_back;
    // xyz the eye, w pixels of the picture a metre fills a metre away
    vec4 u_eye;
    // xyz the history's eye, w 1 when it may be read
    vec4 u_eye_before;
    // xy the picture, zw the kept light's texture, 0 without one
    vec4 u_size;
    // x frames so far, y 1 when the screen was traced too, z most frames a history holds, w the
    // brightest a ray may be
    vec4 u_ray;
    // x 1 while what glows from dusk on glows, y 1 to add up all rays under a still camera, unfiltered
    vec4 u_look;
};

// surfaces rougher than this take the picture of their room, and from the first on they go over into it
const float REFLECT_ROUGH_FROM = 0.45;
const float REFLECT_ROUGHEST = 0.55;

// metres across the cone of a reflection `far` metres off its surface
float reflect_spread(float roughness, float far)
{
    return roughness * roughness * 1.2 * far;
}

// whether `n` from the G-buffer is a normal. Along the seams of some models it is none, and one such
// pixel would spread through the history. Told by its bits, as arithmetic may take it that no number is broken
bool reflect_faces(vec3 n)
{
    uint length2 = floatBitsToUint(dot(n, n));
    return length2 > floatBitsToUint(0.25) && length2 < floatBitsToUint(4.0);
}

#endif
