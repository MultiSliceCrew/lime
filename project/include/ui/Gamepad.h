#pragma once

#include <system/CFFI.h>

namespace lime
{

	class Gamepad
	{
	  public:
		static bool Connect(int id);
		static bool Disconnect(int id);
		static void AddMapping(const char *content);
		static char *GetDeviceGUID(int id);
		static const char *GetDeviceName(int id);
		static value GetPowerInfo(int id);
		static void Rumble(int id, double lowFrequencyRumble, double highFrequencyRumble, int duration);
		static void SetLED(int id, int red, int green, int blue);
		static void RumbleTriggers(int id, double leftRumble, double rightRumble, int duration);
		static int GetCapabilities(int id);
	};

} // namespace lime