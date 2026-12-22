#version 450

// Fills the clouds' map from above once: r where a cloud stands, spread evenly over 0 to 1 so a
// threshold covers exactly that share of the sky, g how tall it grows.

layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 fragment_color;

#include "visu/cloud_noise.glsl"

void main()
{
    vec3 p = vec3(v_uv, 0.5);
    // pushed about, so no cloud is round and no two meet along a straight line
    vec2 push = vec2(cloud_perlin(p * 9.0, 9, 21u), cloud_perlin(p * 9.0, 9, 22u)) * 0.022
        + vec2(cloud_perlin(p * 37.0, 37, 23u), cloud_perlin(p * 37.0, 37, 24u)) * 0.007;
    vec2 at = v_uv + push;
    float groups = cloud_perlin(p * 3.0, 3, 3u) * 0.7 + cloud_perlin(p * 7.0, 7, 4u) * 0.5;
    float big = cloud_worley(vec3(at * 13.0, 0.5), 13, 5u);
    float middle = cloud_worley(vec3(at * 23.0, 0.5), 23, 6u) * 0.86;
    float small = cloud_worley(vec3(at * 41.0, 0.5), 41, 7u) * 0.66;
    float raw = max(max(big, middle), small) + groups * 0.42;
    // the share of the map that lies lower: a logistic spread fitted to the filled map
    float even = 1.0 / (1.0 + exp(-9.6 * (raw - 0.599)));
    // a wide cloud grows tall, a small one stays low
    float tall = 0.05 + 0.75 * big + 0.8 * cloud_perlin(p * 11.0, 11, 8u) + groups * 0.25;
    fragment_color = vec4(even, clamp(tall, 0.0, 1.0), 0.0, 1.0);
}
