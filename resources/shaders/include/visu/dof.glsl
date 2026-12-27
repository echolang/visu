/**
 * How wide a point's disk is on this lens. The includer binds `gbuffer_position` and the camera.
 */
#ifndef VISU_DOF_GLSL
#define VISU_DOF_GLSL

layout(std140, set = 0, binding = 0) uniform Dof {
    // x metres in focus, y how strongly it falls off, z the largest disk in pixels, w half the
    // metres round the focus that stay sharp
    vec4 u_dof;
};

float depth_at(vec2 uv)
{
    vec4 p = textureLod(gbuffer_position, uv, 0.0);
    return p.a < 0.5 ? 20000.0 : max(-(mat3(u_view) * p.xyz).z, 0.02);
}

// the radius of a point's disk in pixels
float disk(float depth)
{
    float away = max(abs(depth - u_dof.x) - u_dof.w, 0.0);
    return min(away / depth * u_dof.y, 1.0) * u_dof.z;
}
#endif
