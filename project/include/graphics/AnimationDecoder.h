#pragma once

#include <graphics/ImageBuffer.h>
#include <utils/File.h>

namespace lime
{

	class AnimationDecoder
	{
	  public:
		AnimationDecoder();
		~AnimationDecoder();

		static bool IsReadable(File *file, const char *type);

		bool Open(File *file, const char *type);
		bool GetFrame(ImageBuffer *imageBuffer, int *duration);
		int GetStatus();
		bool Reset();

	  private:
		File *file;
		void *handle;
	};

} // namespace lime
