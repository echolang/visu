#version 450

// One face and level of the sky's light under a covered sky (visu::graphics::VeiledSky): the two
// blended states of the environment, mixed towards an overcast dome.

layout(location = 0) in vec3 v_position;
layout(location = 0) out vec4 frag_color;

layout(std140, set = 0, binding = 0) uniform VeiledSkyUniforms {
    mat4 u_projection;
    mat4 u_view;
    // rgb the deck's mean radiance, w how far it is closed
    vec4 u_deck;
    // x blend towards the second state, y the level, z 1 for irradiance, w roughness
    vec4 u_params;
};

layout(set = 1, binding = 0) uniform samplerCube u_from;
layout(set = 1, binding = 1) uniform samplerCube u_to;

#include "visu/overcast.glsl"

void main()
{
    vec3 dir = normalize(v_position);
    vec3 clear = mix(textureLod(u_from, dir, u_params.y).rgb, textureLod(u_to, dir, u_params.y).rgb, u_params.x);
    vec3 grey;
    if (u_params.z > 0.5) {
        // the hemisphere's share by how far the surface leans, times pi as the light pass divides by it
        float up = dir.y * 0.5 + 0.5;
        vec3 above = u_deck.rgb * mix(0.62, 1.0, max(dir.y, 0.0));
        grey = 3.14159265 * mix(u_deck.rgb * vec3(0.17, 0.16, 0.12), above, up);
    } else {
        grey = overcast(dir, u_deck.rgb, 0.03 + 0.7 * u_params.w);
    }
    frag_color = vec4(mix(clear, grey, u_deck.w), 1.0);
}
