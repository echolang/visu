#version 450

// visu::graphics::EnclosurePass: the frame's occlusion with the share of the outdoor light that
// reaches the pixel beside it. r the screen-space occlusion as it was, g the share for the
// diffuse ambient (toward the normal), b for the specular (toward the reflection). 1 outside
// every enclosure.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
layout(set = 1, binding = 1) uniform sampler2D gbuffer_normal;
layout(set = 1, binding = 2) uniform sampler2D ssao;

#define VISU_ENCLOSURE_VIEWS_SLOT 0
#define VISU_ENCLOSURE_BLOCKS_SLOT 0
#define VISU_ENCLOSURE_SHOWN_SLOT 1
#include "visu/enclosure_light.glsl"

void main()
{
    float ao = texture(ssao, v_uv).r;
    fragment_color = vec4(ao, 1.0, 1.0, 1.0);
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        return;
    }
    vec3 N = normalize(texture(gbuffer_normal, v_uv).xyz);
    vec3 R = reflect(normalize(position.xyz), N);
    vec3 world = position.xyz + u_camera_position.xyz;
    fragment_color.gb = enclosure_light(world, N, R);
}
