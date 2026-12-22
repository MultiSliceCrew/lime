#include <graphics/AnimationDecoder.h>
#include <graphics/ImageBuffer.h>
#include <SDL3/SDL.h>
#include <SDL3_image/SDL_image.h>

namespace lime
{
	AnimationDecoder::AnimationDecoder()
	{
		file = nullptr;
		handle = nullptr;
	}

	AnimationDecoder::~AnimationDecoder()
	{
		if (handle)
		{
			IMG_CloseAnimationDecoder((IMG_AnimationDecoder *)handle);
			handle = nullptr;
		}

		if (file)
		{
			file->Close();

			delete file;
		}
	}

	static bool IsAnimation(IMG_AnimationDecoder *decoder)
	{
		return SDL_HasProperty(IMG_GetAnimationDecoderProperties(decoder), IMG_PROP_METADATA_LOOP_COUNT_NUMBER);
	}

	bool AnimationDecoder::IsReadable(File *file, const char *type)
	{
		if (!file || !file->handle)
		{
			return false;
		}

		SDL_IOStream *stream = (SDL_IOStream *)file->handle;

		Sint64 start = SDL_TellIO(stream);

		IMG_AnimationDecoder *decoder = IMG_CreateAnimationDecoder_IO(stream, false, type);

		bool readable = false;

		if (decoder)
		{
			readable = IsAnimation(decoder);
			IMG_CloseAnimationDecoder(decoder);
		}

		if (start >= 0)
		{
			SDL_SeekIO(stream, start, SDL_IO_SEEK_SET);
		}

		return readable;
	}

	bool AnimationDecoder::Open(File *file, const char *type)
	{
		if (!file || !file->handle)
		{
			return false;
		}

		IMG_AnimationDecoder *decoder = IMG_CreateAnimationDecoder_IO((SDL_IOStream *)file->handle, false, type);

		if (decoder && !IsAnimation(decoder))
		{
			IMG_CloseAnimationDecoder(decoder);
			decoder = nullptr;
		}

		if (!decoder)
		{
			file->Close();

			delete file;

			return false;
		}

		this->file = file;

		this->handle = decoder;

		return true;
	}

	bool AnimationDecoder::GetFrame(ImageBuffer *imageBuffer, int *duration)
	{
		if (!handle || !imageBuffer)
		{
			return false;
		}

		SDL_Surface *frame = nullptr;

		Uint64 frameDuration = 0;

		bool success = IMG_GetAnimationDecoderFrame((IMG_AnimationDecoder *)handle, &frame, &frameDuration);

		if (!success || !frame)
		{
			return false;
		}

		if (frame->format != SDL_PIXELFORMAT_RGBA32)
		{
			SDL_Surface *old_frame = frame;
			frame = SDL_ConvertSurface(old_frame, SDL_PIXELFORMAT_RGBA32);
			SDL_DestroySurface(old_frame);
		}

		if (!frame)
		{
			return false;
		}

		imageBuffer->Resize(frame->w, frame->h, 32);

		memcpy(imageBuffer->data->buffer->b, frame->pixels, frame->h * frame->pitch);

		if (duration)
		{
			(*duration) = (int)frameDuration;
		}

		SDL_DestroySurface(frame);

		return true;
	}

	int AnimationDecoder::GetStatus()
	{
		return handle ? IMG_GetAnimationDecoderStatus((IMG_AnimationDecoder *)handle) : IMG_DECODER_STATUS_INVALID;
	}

	bool AnimationDecoder::Reset()
	{
		if (!handle)
		{
			return false;
		}

		return IMG_ResetAnimationDecoder((IMG_AnimationDecoder *)handle);
	}
} // namespace lime
