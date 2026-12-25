#version 450

layout(location = 0) in vec2 aPos;
layout(location = 1) in vec2 aUv;
layout(location = 2) in vec4 aColor;

layout(location = 0) out vec2 vUv;
layout(location = 1) out vec4 vColor;

layout(std140, set = 0, binding = 0) uniform PixelFrame
{
    vec4 view;
};

void main()
{
    vUv = aUv;
    vColor = aColor;
    gl_Position = vec4(2.0 * aPos.x / view.x - 1.0, 1.0 - 2.0 * aPos.y / view.y, 0.0, 1.0);
}
