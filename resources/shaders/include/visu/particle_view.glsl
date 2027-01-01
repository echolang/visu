/**
 * What ParticlePass draws with (visu::graphics::ParticleUniforms, std140).
 */
#ifndef VISU_PARTICLE_VIEW_GLSL
#define VISU_PARTICLE_VIEW_GLSL

layout(std140, set = 0, binding = 0) uniform ParticleUniforms {
    // the camera without TAA's shift: this is drawn after the resolve
    mat4 u_particle_view;
    // rgb the light from all round, w 1 while the soft ones lie in a picture of their own
    vec4 u_ambient;
    // rgb the sun's or the moon's
    vec4 u_key;
    // xyz the way to it, w 1 with shadows
    vec4 u_toward;
    // width and height of what is drawn into, one over them
    vec4 u_target;
    vec4 u_cluster_head;
    vec4 u_cluster_z;
    vec4 u_vsm;
    // the cascades of the light in the sky; w of `u_toward` is 1 while there are any
    mat4 u_sky_space[5];
};

#endif
