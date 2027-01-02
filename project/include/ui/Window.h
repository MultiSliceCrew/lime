#pragma once

#include <app/Application.h>
#include <deque>
#include <graphics/ImageBuffer.h>
#include <math/Rectangle.h>
#include <SDL3/SDL.h>
#include <stdint.h>
#include <system/CFFI.h>
#include <system/DisplayMode.h>
#include <ui/Cursor.h>

namespace lime
{

	enum WindowVSyncMode
	{
		WINDOW_VSYNC_ADAPTIVE = -1,
		WINDOW_VSYNC_OFF = 0,
		WINDOW_VSYNC_ON = 1,
	};

	enum WindowFlags
	{
		WINDOW_FLAG_FULLSCREEN = 0x00000001,
		WINDOW_FLAG_TRANSPARENT = 0x00000002,
		WINDOW_FLAG_BORDERLESS = 0x00000004,
		WINDOW_FLAG_RESIZABLE = 0x00000008,
		WINDOW_FLAG_VSYNC = 0x00000010,
		WINDOW_FLAG_ANTIALIASING_2X = 0x00000020,
		WINDOW_FLAG_ANTIALIASING_4X = 0x00000040,
		WINDOW_FLAG_ANTIALIASING_8X = 0x00000080,
		WINDOW_FLAG_ALLOW_SHADERS = 0x00000100,
		WINDOW_FLAG_REQUIRE_SHADERS = 0x00000200,
		WINDOW_FLAG_DEPTH_BUFFER = 0x00000400,
		WINDOW_FLAG_STENCIL_BUFFER = 0x00000800,
		WINDOW_FLAG_ALLOW_HIGHDPI = 0x00001000,
		WINDOW_FLAG_HIDDEN = 0x00002000,
		WINDOW_FLAG_MINIMIZED = 0x00004000,
		WINDOW_FLAG_MAXIMIZED = 0x00008000,
		WINDOW_FLAG_ALWAYS_ON_TOP = 0x00010000,
		WINDOW_FLAG_COLOR_DEPTH_32_BIT = 0x00020000
	};

	class Application;

	struct Window
	{
		Application *currentApplication;
		int flags;
		SDL_Window *sdlWindow;
#ifdef LIME_OPENGL
		SDL_GLContext context;
#endif

		Window(Application *application, int width, int height, int flags, value title);
		~Window();

		bool CreateRenderer();
		void SetAlwaysOnTop(bool alwaysOnTop);
		void SetBorderless(bool borderless);
		void *GetContext();
		void SetCursor(SystemCursor cursor);
		int GetDisplay();
		value GetDisplayMode();
		void SetDisplayMode(value displayMode);
		double GetDisplayScale();
		void SetFullscreen(bool fullscreen);
		void *GetHandle();
		int GetHeight();
		int GetWidth();
		void Resize(int width, int height);
		void SetMinimumSize(int width, int height);
		void SetMaximumSize(int width, int height);
		void SetIcon(value buffer);
		void SetIconWithAlternatives(value buffer, value altBuffers);
		uint32_t GetID();
		void SetMaximized(bool maximized);
		void SetMinimized(bool minimized);
		bool GetMouseLock();
		void SetMouseLock(bool mouseLock);
		float GetOpacity();
		void SetOpacity(float opacity);
		void SetResizable(bool resizable);
		double GetScale();
		bool GetTextInputEnabled();
		void SetTextInputEnabled(bool enabled);
		void SetTextInputRect(value rect);
		void SetTitle(value title);
		void SetVisible(bool visible);
		bool SetVSyncMode(int mode);
		int GetX();
		int GetY();
		void Move(int x, int y);
		int Alert(int type, value message, value title, value buttons);
		void Close();
		void ContextFlip();
		void ContextMakeCurrent();
		void Focus();
		void WarpMouse(int x, int y);
		bool SetFrameQueueLimit(int frames);
		double GetFrameQueueWait();
		void GetSafeArea(int *x, int *y, int *width, int *height);
		void SetTextInputOptions(int type, int capitalization, bool autocorrect, bool multiline);
		bool Flash(int operation);
		bool SetProgressState(int state);
		bool SetProgressValue(float value);
		bool GetKeyboardGrab();
		bool SetKeyboardGrab(bool grabbed);
		bool SetMouseRect(Rectangle *rect);
		bool SetAspectRatio(float minAspect, float maxAspect);
		bool SetFocusable(bool focusable);
		bool ShowSystemMenu(int x, int y);

	  private:
		void LimitFrameQueue();

		std::deque<void *> frameFences;
		int frameQueueLimit = 0;
		int frameQueueFailures = 0;
		double frameQueueWait = 0;
		bool hasTextInputOptions = false;
		int textInputType = 0;
		int textInputCapitalization = 0;
		bool textInputAutocorrect = true;
		bool textInputMultiline = false;
	};

} // namespace lime
