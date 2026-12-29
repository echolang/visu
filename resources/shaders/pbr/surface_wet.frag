#version 450

// visu::graphics::SurfaceWeatherPass, multiplied over the G-buffer: what is wet is darker by how much
// water it takes in, and glossier
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_albedo;
layout(location = 1) out vec4 o_material;

layout(set = 1, binding = 0) uniform sampler2D u_mask;

void main()
{
    vec4 mask = textureLod(u_mask, v_uv, 0.0);
    float wet = max(mask.r, mask.g);
    if (wet < 0.004) {
        discard;
    }

    // what lies under a puddle is seen through dirty water
    float dark = (1.0 - wet * mask.a * 0.5) * (1.0 - 0.4 * mask.g);
    // the colour gets deeper, not only darker
    o_albedo = vec4(vec3(dark, dark, dark) - vec3(0.0, 0.01, 0.02) * wet * mask.a, 1.0);
    o_material = vec4(1.0 - 0.62 * mask.r * (0.5 + 0.5 * mask.a), 1.0, 1.0, 1.0);
}
