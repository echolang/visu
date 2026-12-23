/**
 * How a surface answers light beyond roughness and metal, in the alpha of the GBuffer's material
 * attachment (8 bits; visu::graphics::Material.finish packs it). 1 is plain: every writer that
 * knows nothing of finishes leaves it there. 255 down to 128 releases the dielectric highlight
 * cap (`specular`: leather, satin, lacquer), 127 down to 0 adds cloth sheen (`sheen`: linen,
 * wool, velvet). A surface has one or the other.
 */
#ifndef VISU_FINISH_GLSL
#define VISU_FINISH_GLSL

#include "visu/gbuffer_id.glsl"

const float FINISH_PLAIN = 1.0;

// x the share of the highlight cap released, y the sheen, both 0 to 1
vec2 finish_decode(float a)
{
    float code = floor(a * 255.0 + 0.5);
    if (code >= 128.0) {
        return vec2((255.0 - code) / 127.0, 0.0);
    }
    return vec2(0.0, (127.0 - code) / 127.0);
}

// the finish of a surface of kind `id`: a leaf keeps other things in the byte (visu/leaf.glsl)
vec2 finish_decode(float a, uint id)
{
    return finish_decode(id == GBUFFER_ID_FOLIAGE ? FINISH_PLAIN : a);
}

#endif
