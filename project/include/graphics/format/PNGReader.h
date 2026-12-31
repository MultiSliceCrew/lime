#pragma once

#include <graphics/ImageBuffer.h>
#include <stddef.h>

namespace lime
{

	struct PNGHeader
	{
		int width;
		int height;
		int bitDepth;
		int colorType;
		bool interlaced;
	};

	class PNGReader
	{
	  public:
		static bool ReadHeader(const unsigned char *data, size_t length, PNGHeader *header);
		static bool Decode(const unsigned char *data, size_t length, ImageBuffer *imageBuffer, PixelFormat format = RGBA32, bool premultiplied = false);
		static unsigned char *Encode(const unsigned char *pixels, int width, int height, int stride, int level, size_t *length);
	};

} // namespace lime
