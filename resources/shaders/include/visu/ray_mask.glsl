// the instance mask bits a top-level row carries and a trace selects by, and the row options;
// visu::graphics RAY_MASK_* mirror them
#ifndef VISU_RAY_MASK_GLSL
#define VISU_RAY_MASK_GLSL

#define RAY_MASK_OPAQUE 1u
#define RAY_MASK_CUTOUT 2u
#define RAY_MASK_GRASS 4u
#define RAY_MASK_SKINNED 8u
#define RAY_MASK_ALL 0xFFu

// instance options (the same bits on both backends): force every geometry opaque, or not
#define RAY_ROW_OPAQUE 4u
#define RAY_ROW_NON_OPAQUE 8u

#endif
