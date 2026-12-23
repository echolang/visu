#version 450

// visu::graphics::GroundMarksPass: marks laid over whatever stands on the ground, grass and trees
// included, in display colours over the finished frame.
layout(location = 0) in vec2 v_uv;
layout(location = 0) out vec4 o_color;

#include "visu/camera.glsl"

// GROUND_MARKS_MOST
const int MARKS = 32;

struct Mark {
    // xy the middle (world x and z), z the radius, w the share of it that is filled whole
    vec4 place;
    // rgb the colour, a how much the filling covers
    vec4 color;
    // x 1 for a square, y how much the rim covers
    vec4 shape;
};

layout(std140, set = 0, binding = 0) uniform GroundMarksUniforms {
    // x how many
    vec4 u_count;
    Mark u_marks[MARKS];
};

layout(set = 1, binding = 0) uniform sampler2D gbuffer_position;

void main()
{
    vec4 position = texture(gbuffer_position, v_uv);
    if (position.a < 0.5) {
        discard;
    }

    vec2 at = position.xz + u_camera_position.xz;
    // metres a pixel spans at this distance
    float pixel = length(position.xyz) * 2.0 / (abs(u_projection[1][1]) * u_resolution.y);
    vec3 color = vec3(0.0);
    float left = 1.0;
    int count = int(u_count.x);
    for (int i = 0; i < count; i++) {
        Mark mark = u_marks[i];
        vec2 off = abs(at - mark.place.xy);
        float far = mark.shape.x > 0.5 ? max(off.x, off.y) : length(off);
        float radius = mark.place.z;
        float rim = max(pixel * 1.5, min(radius * 0.006, 0.3));
        if (far > radius + rim * 2.0) {
            continue;
        }

        float fill = mark.color.a * (1.0 - smoothstep(mark.place.w, 1.0001, far / radius));
        float edge = mark.shape.y * (1.0 - smoothstep(rim * 0.5, rim * 1.5, abs(far - radius)));
        float cover = max(fill, edge);
        color = mix(color, mark.color.rgb, cover);
        left *= 1.0 - cover;
    }

    if (left > 0.998) {
        discard;
    }

    float cover = 1.0 - left;
    o_color = vec4(color / cover, cover);
}
