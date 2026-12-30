#version 450

// visu::graphics::EnclosurePass, after ReflectionRays: metal as smooth as a mirror shows the lamps
// themselves, so the light pass gives it no highlight of them. Laid over the G-buffer's albedo,
// which is all such a surface reflects by; what it reflects is in the emissive by now.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

layout(set = 1, binding = 0) uniform sampler2D gbuffer_material;
layout(set = 1, binding = 1) uniform sampler2D u_found;

const float MIRROR_FROM = 0.2;
const float MIRROR_WHOLE = 0.12;

void main()
{
    vec4 material = texture(gbuffer_material, v_uv);
    float share = material.g * (1.0 - smoothstep(MIRROR_WHOLE, MIRROR_FROM, material.r));
    if (share < 0.01) {
        discard;
    }
    fragment_color = vec4(vec3(0.0), share * texture(u_found, v_uv).a);
}
