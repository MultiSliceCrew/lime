#pragma once

#include <system/CFFI.h>

namespace lime
{

	enum ApplicationEventType
	{
		THEME_CHANGE,
		UPDATE,
		EXIT,
		LOW_MEMORY,
		BACKGROUND,
		FOREGROUND,
		TERMINATE
	};

	struct ApplicationEvent
	{
		double deltaTime;
		ApplicationEventType type;

		static AutoGCRoot *callback;
		static AutoGCRoot *eventObject;

		ApplicationEvent();

		static void Dispatch(ApplicationEvent *event);
	};

} // namespace lime
