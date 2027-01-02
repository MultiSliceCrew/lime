#pragma once

#include <utils/File.h>

namespace lime
{

	class AnimationDecoder
	{
	  public:
		AnimationDecoder();
		~AnimationDecoder();

		static bool IsReadable(File *file, const char *type);

		bool Open(File *file, value type);
		bool GetFrame(value frame);
		int GetStatus();
		bool Reset();

	  private:
		File *file;
		void *handle;
	};

} // namespace lime
