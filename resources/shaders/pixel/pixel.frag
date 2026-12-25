#version 450

layout(location = 0) in vec2 vUv;
layout(location = 1) in vec4 vColor;

layout(location = 0) out vec4 FragColor;

layout(set = 1, binding = 0) uniform sampler2D uTex;

// what is drawn is a display colour and the canvas an sRGB texture, which encodes what it is given
vec3 to_linear(vec3 c)
{
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
}

void main()
{
    // a plain box carries no place in a texture
    vec4 tex = texture(uTex, vUv);
    vec4 c = vUv.x < 0.0 ? vColor : vColor * tex;
    FragColor = vec4(to_linear(clamp(c.rgb, 0.0, 1.0)) * c.a, c.a);
}
