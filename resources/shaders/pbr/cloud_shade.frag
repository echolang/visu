#version 450

// visu::graphics::CloudShadePass: how much of the key light the clouds hold back at a pixel, added to
// the alpha of the G-buffer's normal, where every writer leaves 0. The light pass has that texel in
// hand anyway, so the clouds cost it no fetch and no register.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"
#include "visu/cloud_shade.glsl"

layout(std140, set = 0, binding = 0) uniform CloudShadeUniforms {
    vec4 u_place;
    vec4 u_light;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D cloud_shadow;

void main()
{
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        discard;
    }
    fragment_color = vec4(0.0, 0.0, 0.0, 1.0 - cloud_shade(cloud_shadow, u_place, u_light, position.xyz + u_camera_position.xyz));
}
