#include <climits>
#include <graphics/format/PNG.h>
#include <graphics/format/PNGReader.h>
#include <graphics/ImageBuffer.h>
#include <graphics/PixelFormat.h>
#include <SDL3/SDL.h>
#include <SDL3_image/SDL_image.h>
#include <system/System.h>
#include <utils/File.h>

namespace lime
{

	static bool DecodeWithReader(File *file, ImageBuffer *imageBuffer, PixelFormat format, bool premultiplied)
	{
		SDL_IOStream *stream = (SDL_IOStream *)file->handle;
		const Sint64 start = SDL_TellIO(stream);
		const Sint64 size = SDL_GetIOSize(stream);

		if (start < 0 || size <= start || size - start > INT_MAX)
		{
			return false;
		}

		const size_t length = (size_t)(size - start);
		const unsigned char *memory = (const unsigned char *)SDL_GetPointerProperty(SDL_GetIOProperties(stream), SDL_PROP_IOSTREAM_MEMORY_POINTER, NULL);

		if (memory)
		{
			return PNGReader::Decode(memory + start, length, imageBuffer, format, premultiplied);
		}

		unsigned char *data = (unsigned char *)SDL_malloc(length);

		if (!data)
		{
			return false;
		}

		bool success;

		{
			FileBlocking blocking(file);
			success = SDL_ReadIO(stream, data, length) == length;
		}

		success = success && PNGReader::Decode(data, length, imageBuffer, format, premultiplied);
		SDL_free(data);

		if (!success)
		{
			SDL_SeekIO(stream, start, SDL_IO_SEEK_SET);
		}

		return success;
	}

	bool PNG::Decode(File *file, ImageBuffer *imageBuffer)
	{
		const PixelFormat format = imageBuffer->format;
		const bool premultiplied = imageBuffer->premultiplied;

		imageBuffer->format = RGBA32;
		imageBuffer->premultiplied = false;

		if (!file->handle)
		{
			return false;
		}

		if (!IMG_isPNG((SDL_IOStream *)file->handle))
		{
			return false;
		}

		if (DecodeWithReader(file, imageBuffer, format, premultiplied))
		{
			return true;
		}

		SDL_Surface *surface;

		{
			FileBlocking blocking(file);
			surface = IMG_LoadPNG_IO((SDL_IOStream *)file->handle);
		}

		if (!surface)
		{
			return false;
		}

		if (surface->format == SDL_PIXELFORMAT_INDEX8)
		{
			SDL_Palette *palette = SDL_GetSurfacePalette(surface);

			if (palette)
			{
				Uint32 key = 0;
				bool hasKey = SDL_SurfaceHasColorKey(surface) && SDL_GetSurfaceColorKey(surface, &key);

				imageBuffer->Resize(surface->w, surface->h, 32);

				unsigned char *dst = imageBuffer->data->buffer->b;
				const unsigned char *src = (const unsigned char *)surface->pixels;

				for (int y = 0; y < surface->h; y++)
				{
					const unsigned char *row = src + (size_t)y * surface->pitch;

					for (int x = 0; x < surface->w; x++)
					{
						unsigned char index = row[x];
						SDL_Color color = {0, 0, 0, 0};

						if (index < palette->ncolors)
						{
							color = palette->colors[index];
						}

						if (hasKey && index == key)
						{
							color.a = 0;
						}

						*dst++ = color.r;
						*dst++ = color.g;
						*dst++ = color.b;
						*dst++ = color.a;
					}
				}

				SDL_DestroySurface(surface);

				return true;
			}
		}

		if (surface->format != SDL_PIXELFORMAT_RGBA32)
		{
			SDL_Surface *old_surface = surface;
			surface = SDL_ConvertSurface(old_surface, SDL_PIXELFORMAT_RGBA32);
			SDL_DestroySurface(old_surface);
		}

		if (!surface)
		{
			return false;
		}

		imageBuffer->Resize(surface->w, surface->h, 32);

		size_t rowBytes = (size_t)surface->w * 4;
		unsigned char *target = imageBuffer->data->buffer->b;
		const unsigned char *source = (const unsigned char *)surface->pixels;

		for (int y = 0; y < surface->h; y++)
		{
			memcpy(target + (size_t)y * rowBytes, source + (size_t)y * surface->pitch, rowBytes);
		}

		SDL_DestroySurface(surface);

		return true;
	}

	bool PNG::Encode(ImageBuffer *imageBuffer, Bytes *bytes)
	{
		if (!bytes)
		{
			return false;
		}

		size_t length = 0;
		unsigned char *file = PNGReader::Encode(imageBuffer->data->buffer->b, imageBuffer->width, imageBuffer->height, imageBuffer->Stride(), 6, &length);

		if (file)
		{
			bytes->Resize((int)length);
			memcpy(bytes->b, file, length);
			free(file);
			return true;
		}

		SDL_Surface *surface = SDL_CreateSurfaceFrom(imageBuffer->width, imageBuffer->height, SDL_PIXELFORMAT_RGBA32, imageBuffer->data->buffer->b, imageBuffer->Stride());

		if (!surface)
		{
			return false;
		}

		SDL_IOStream *dst = SDL_IOFromDynamicMem();

		if (!dst)
		{
			SDL_DestroySurface(surface);

			return false;
		}

		bool success;

		if (bytes)
		{
			success = IMG_SavePNG_IO(surface, dst, false);

			if (success)
			{
				int64_t size = SDL_TellIO(dst);

				if (size <= 0 || size > INT_MAX)
				{
					success = false;
				}
				else
				{
					SDL_SeekIO(dst, 0, SDL_IO_SEEK_SET);
					bytes->Resize((int)size);
					SDL_ReadIO(dst, bytes->b, (size_t)size);
				}
			}
		}
		else
		{
			success = false;
		}

		SDL_CloseIO(dst);
		SDL_DestroySurface(surface);

		return success;
	}

} // namespace lime
