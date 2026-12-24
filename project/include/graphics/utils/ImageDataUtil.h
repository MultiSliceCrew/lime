#ifndef LIME_GRAPHICS_UTILS_IMAGE_DATA_UTIL_H
#define LIME_GRAPHICS_UTILS_IMAGE_DATA_UTIL_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void lime_image_util_multiply_alpha (uint8_t* data, int pixels, int format);
void lime_image_util_unmultiply_alpha (uint8_t* data, int pixels, int format);
void lime_image_util_fill_rect (uint8_t* data, int stride, int offset, int width, int height, uint32_t rgba, int format, int premultiplied);
void lime_image_util_set_format (uint8_t* data, int pixels, int fromFormat, int toFormat);
void lime_image_util_color_transform (uint8_t* data, int stride, int offset, int width, int height, int format, int premultiplied, const uint8_t* tables);
void lime_image_util_convert (uint8_t* dest, int destStride, int destOffset, int destFormat, int destPremultiplied, const uint8_t* source, int sourceStride, int sourceOffset, int sourceFormat, int sourcePremultiplied, int width, int height);
void lime_image_util_blend (uint8_t* dest, int destStride, int destOffset, int destFormat, int destPremultiplied, const uint8_t* source, int sourceStride, int sourceOffset, int sourceFormat, int sourcePremultiplied, int width, int height);
int lime_image_util_stack_blur (uint8_t* data, int width, int height, int radiusX, int radiusY, int iterations);
int lime_image_util_blur_alpha (uint8_t* data, int width, int height, int alphaOffset, int radiusX, int radiusY, int iterations, const uint8_t* palette);
int lime_image_util_resize (uint8_t* dest, const uint8_t* source, const int* params);

#ifdef __cplusplus
}
#endif

#endif
