/**
 * The bank's material table the GPU-driven programs read by a meshlet's material index. Mirrors
 * visu::graphics::ModelMaterialGpu: the four vectors of ModelMaterialData, the surface row, then each map's slot in
 * the bank's TextureTable (the white or flat fallback when the material has none; the flags in
 * factors.z still say which maps are real). Every model map samples with table sampler 0. The
 * includer includes visu/bindless.glsl and enables GL_EXT_nonuniform_qualifier.
 */
#ifndef VISU_MATERIAL_TABLE_GLSL
#define VISU_MATERIAL_TABLE_GLSL

struct ModelMaterial {
    // rgb albedo fallback, a alpha cutoff (0 = opaque)
    vec4 base_color;
    // roughness, metallic, map presence flags, parallax relief in tiles (an impostor: the
    // pictures along each side of its atlas)
    vec4 factors;
    // uv scale, parallax most steps and as its fraction the height that lies on the mesh, parallax fade in metres
    vec4 uv_scale;
    // rgb multiplies the emissive map; zero writes black and skips the sample. a: how much a pane covers, on a
    // surface with parallax how dark its own shadows are
    vec4 emissive;
    // x 1 when each copy is cropped by its seed, y breakup strength, z 1 / its size in metres,
    // w the detail map's table slot
    vec4 surface;
    // x detail tiles per tile of the other maps, y its strength (0 = none), z the
    // metres of a tile of its grain (visu/grain.glsl, 0 = none), w the
    // finish the light pass reads (visu/finish.glsl; 1 = plain)
    vec4 detail;
    // albedo, normal, roughness, metallic
    uvec4 maps0;
    // ao, alpha, emissive, height
    uvec4 maps1;
};

layout(std430, set = 2, binding = 8) readonly buffer MaterialTable {
    ModelMaterial materials[];
};

#define MODEL_MAP_ALBEDO 1
#define MODEL_MAP_NORMAL 2
#define MODEL_MAP_ROUGHNESS 4
#define MODEL_MAP_METALLIC 8
#define MODEL_MAP_AO 16
#define MODEL_MAP_ALPHA 32
// the material's glow burns only while the lamps are lit (Material.duskEmission)
#define MODEL_DUSK_EMISSION 128
// thin leaves, lit from behind as well (Material.leaf)
#define MODEL_LEAF 256
// a person's surface (Material.people): a colour over its map, then skin, hair and eye
#define MODEL_CLOTH 512
#define MODEL_SKIN 1024
#define MODEL_HAIR 2048
#define MODEL_EYE 4096
#define PEOPLE_MASK 8192
#define PEOPLE_MARKS 16384
#define PEOPLE_STITCHES 32768
// its paint comes off where the row's wear says so (Material.peels)
#define MODEL_PEELS 65536
#define MODEL_TABLE_SAMPLER 0u

// true where the material's cutoff drops the fragment at mesh uv `meshUv`
bool table_alpha_cutout(ModelMaterial mat, vec2 meshUv)
{
    vec2 uv = meshUv * mat.uv_scale.xy;
    int flags = int(mat.factors.z + 0.5);
    float alpha = 1.0;
    if ((flags & MODEL_MAP_ALBEDO) != 0) {
        alpha = table_sample(mat.maps0.x, MODEL_TABLE_SAMPLER, uv).a;
    }
    if ((flags & MODEL_MAP_ALPHA) != 0) {
        alpha = table_sample(mat.maps1.y, MODEL_TABLE_SAMPLER, uv).r;
    }
    return mat.base_color.a > 0.0 && alpha < mat.base_color.a;
}

// the same at a stated mip `lod`, for a stage without derivatives
bool table_alpha_cutout_lod(ModelMaterial mat, vec2 meshUv, float lod)
{
    if (mat.base_color.a <= 0.0) {
        return false;
    }

    vec2 uv = meshUv * mat.uv_scale.xy;
    int flags = int(mat.factors.z + 0.5);
    float alpha = 1.0;
    if ((flags & MODEL_MAP_ALBEDO) != 0) {
        alpha = table_sample_lod(mat.maps0.x, MODEL_TABLE_SAMPLER, uv, lod).a;
    }
    if ((flags & MODEL_MAP_ALPHA) != 0) {
        alpha = table_sample_lod(mat.maps1.y, MODEL_TABLE_SAMPLER, uv, lod).r;
    }
    return alpha < mat.base_color.a;
}

#endif
