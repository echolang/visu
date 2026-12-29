#version 450

// visu::graphics::SkyShadePass: what stands over a place hides part of the sky from it. Multiplied
// onto the G-buffer's material, so only its occlusion (b) changes and every ambient light with it.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/camera.glsl"

layout(std140, set = 0, binding = 0) uniform SkyShadeUniforms {
    // xy the map's low corner, z one over its side in metres, w the height its heights count from
    vec4 u_map;
    // x how strongly it dims, y what is left under the thickest cover
    vec4 u_look;
    // x metres round the eye whose light is traced, y metres over which that fades out: nothing is
    // dimmed there
    vec4 u_reach;
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;
// r the share of the sky seen from the foot, g the foot's height, b the height the shade ends at
layout(set = 1, binding = 1) uniform sampler2D shade_map;

void main()
{
    fragment_color = vec4(1.0);
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        return;
    }

    vec3 world = position.xyz + u_camera_position.xyz;
    vec2 uv = (world.xz - u_map.xy) * u_map.z;
    if (any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) {
        return;
    }

    vec4 shade = textureLod(shade_map, uv, 0.0);
    float up = clamp((world.y - u_map.w - shade.g) / max(shade.b - shade.g, 0.1), 0.0, 1.0);
    float seen = pow(mix(shade.r, 1.0, up * up * (3.0 - 2.0 * up)), u_look.x);
    float dims = mix(u_look.y, 1.0, seen);
    if (u_reach.x > 0.0) {
        dims = mix(1.0, dims, smoothstep(u_reach.x - u_reach.y, u_reach.x, length(position.xyz)));
    }
    fragment_color.b = dims;
}
