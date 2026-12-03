#include <map>
#include <SDL3/SDL.h>
#include <ui/Gamepad.h>

namespace lime
{

	std::map<int, SDL_Gamepad *> gameControllers;

	bool Gamepad::Connect(int id)
	{
		if (!SDL_IsGamepad(id))
			return false;

		SDL_Gamepad *gameController = SDL_OpenGamepad(id);

		if (!gameController)
			return false;

		gameControllers[id] = gameController;

		return true;
	}

	bool Gamepad::Disconnect(int id)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return false;

		SDL_CloseGamepad(it->second);

		gameControllers.erase(it);

		return true;
	}

	void Gamepad::AddMapping(const char *content)
	{
		SDL_AddGamepadMapping(content);
	}

	char *Gamepad::GetDeviceGUID(int id)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return nullptr;

		char *guid = new char[64];
		SDL_GUIDToString(SDL_GetGamepadGUIDForID(id), guid, 64);
		return guid;
	}

	const char *Gamepad::GetDeviceName(int id)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return nullptr;

		return SDL_GetGamepadName(it->second);
	}

	value Gamepad::GetPowerInfo(int id)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return alloc_null();

		int percent = 0;

		SDL_PowerState state = SDL_GetGamepadPowerInfo(it->second, &percent);

		value powerInfo = alloc_empty_object();

		alloc_field(powerInfo, val_id("percent"), alloc_int(percent));

		alloc_field(powerInfo, val_id("state"), alloc_int(state));

		return powerInfo;
	}

	void Gamepad::Rumble(int id, double lowFrequencyRumble, double highFrequencyRumble, int duration)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return;

		lowFrequencyRumble = (lowFrequencyRumble < 0.0) ? 0.0 : (lowFrequencyRumble > 1.0) ? 1.0 : lowFrequencyRumble;
		highFrequencyRumble = (highFrequencyRumble < 0.0) ? 0.0 : (highFrequencyRumble > 1.0) ? 1.0 : highFrequencyRumble;

		SDL_RumbleGamepad(it->second, static_cast<Uint16>(lowFrequencyRumble * 0xFFFF), static_cast<Uint16>(highFrequencyRumble * 0xFFFF), duration);
	}

	void Gamepad::SetLED(int id, int red, int green, int blue)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return;

		red = (red < 0) ? 0 : (red > 255) ? 255 : red;
		green = (green < 0) ? 0 : (green > 255) ? 255 : green;
		blue = (blue < 0) ? 0 : (blue > 255) ? 255 : blue;

		SDL_SetGamepadLED(it->second, red, green, blue);
	}

	void Gamepad::RumbleTriggers(int id, double leftRumble, double rightRumble, int duration)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return;

		leftRumble = (leftRumble < 0.0) ? 0.0 : (leftRumble > 1.0) ? 1.0 : leftRumble;
		rightRumble = (rightRumble < 0.0) ? 0.0 : (rightRumble > 1.0) ? 1.0 : rightRumble;

		SDL_RumbleGamepadTriggers(it->second, static_cast<Uint16>(leftRumble * 0xFFFF), static_cast<Uint16>(rightRumble * 0xFFFF), duration);
	}

	int Gamepad::GetCapabilities(int id)
	{
		auto it = gameControllers.find(id);

		if (it == gameControllers.end())
			return 0;

		SDL_PropertiesID props = SDL_GetGamepadProperties(it->second);

		if (props == 0)
			return 0;

		int result = 0;

		if (SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_RUMBLE_BOOLEAN, false))
			result |= 1;

		if (SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_TRIGGER_RUMBLE_BOOLEAN, false))
			result |= 2;

		if (SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_RGB_LED_BOOLEAN, false))
			result |= 4;

		if (SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_MONO_LED_BOOLEAN, false))
			result |= 8;

		if (SDL_GetBooleanProperty(props, SDL_PROP_GAMEPAD_CAP_PLAYER_LED_BOOLEAN, false))
			result |= 16;

		return result;
	}

} // namespace lime
