#version 450

layout(location = 0) in vec2 vPos;
layout(location = 1) in vec2 vUv;
layout(location = 2) in vec4 vShape;
layout(location = 3) in vec4 vColor;
layout(location = 4) in vec4 vClip;
layout(location = 5) in vec4 vRegion;

layout(location = 0) out vec4 FragColor;

layout(std140, set = 0, binding = 0) uniform UiFrame
{
    vec4 view;
};

layout(set = 1, binding = 0) uniform sampler2D uTex;

float sdRoundBox(vec2 p, vec2 b, float r)
{
    vec2 q = abs(p) - b + vec2(r, r);
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

// distance to an arc about the origin: r its radius, h half its width, a half its sweep, mid the
// way its middle points. Cut square at the ends, or rounded past them
float sdArc(vec2 p, float r, float h, float a, vec2 mid, float rounded)
{
    vec2 q = vec2(abs(p.x * mid.y - p.y * mid.x), dot(p, mid));
    vec2 edge = vec2(sin(a), cos(a));
    float past = q.x * edge.y - q.y * edge.x;
    float band = abs(length(q) - r) - h;
    if (rounded > 0.5) {
        return past > 0.0 ? length(q - edge * r) - h : band;
    }
    return a > 3.1415 ? band : max(band, past);
}

void main()
{
    vec4 color = vColor;
    float cover = 1.0;
    if (vShape.w > 5.5) {
        float d = sdArc(vUv, vShape.x, vShape.y, vShape.z, vRegion.xy, vRegion.z);
        cover = clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0);
    } else if (vShape.w > 4.5) {
        // tiled: vUv counts tiles, vRegion is the source rect (u, v, w, h) to wrap inside;
        // half a texel in so linear filtering never reaches past the rect, lod 0 so the wrap
        // seam cannot pick a coarser mip
        vec2 half_texel = 0.5 / vec2(textureSize(uTex, 0));
        vec2 inside = clamp(fract(vUv) * vRegion.zw, half_texel, vRegion.zw - half_texel);
        vec4 tex = textureLod(uTex, vRegion.xy + inside, 0.0);
        color = vColor * vec4(tex.rgb, 1.0) * tex.a;
    } else if (vShape.w > 3.5) {
        vec4 tex = texture(uTex, vUv);
        color = vColor * vec4(tex.rgb, 1.0) * tex.a;
    } else if (vShape.w > 2.5) {
        float d = abs(sdRoundBox(vUv, vShape.xy, vShape.z)) - 1.0;
        cover = clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0);
    } else if (vShape.w > 1.5) {
        color = vColor * texture(uTex, vUv).r;
    } else if (vShape.w > 0.5) {
        float d = sdRoundBox(vUv, vShape.xy, vShape.z);
        cover = clamp(0.5 - d / max(fwidth(d), 0.0001), 0.0, 1.0);
    }
    if (vClip.z > 0.5 || vClip.w > 0.5) {
        vec2 p = vPos - vClip.xy;
        float cd = sdRoundBox(p, vClip.zw, 0.0);
        color *= clamp(0.5 - cd / max(fwidth(cd), 0.0001), 0.0, 1.0);
    }
    FragColor = color * cover;
}
