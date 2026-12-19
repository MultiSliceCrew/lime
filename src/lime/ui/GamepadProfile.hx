package lime.ui;

import haxe.Json;
import lime.app.Event;

enum abstract GamepadFamily(Int) from Int to Int
{
	var GENERIC = 0;
	var XBOX = 1;
	var PLAYSTATION = 2;
	var NINTENDO = 3;
	var STEAM = 4;

	public function toString():String
	{
		return switch ((cast this : GamepadFamily))
		{
			case XBOX: "xbox";
			case PLAYSTATION: "playstation";
			case NINTENDO: "nintendo";
			case STEAM: "steam";
			default: "generic";
		}
	}
}

enum abstract StickCurve(Int) from Int to Int
{
	var LINEAR = 0;
	var QUADRATIC = 1;
	var CUBIC = 2;
	var EXPONENT = 3;
}

class GamepadProfile
{
	public static var onChange(default, null):Event<GamepadProfile->Void> = new Event<GamepadProfile->Void>();

	public var innerDeadzone:Float = 0.15;
	public var outerDeadzone:Float = 0.95;
	public var triggerDeadzone:Float = 0.05;
	public var curve:StickCurve = LINEAR;
	public var exponent:Float = 1.5;
	public var sensitivity:Float = 1;
	public var invertLeftY:Bool = false;
	public var invertRightY:Bool = false;
	public var invertLeftX:Bool = false;
	public var invertRightX:Bool = false;
	public var swapSticks:Bool = false;
	public var nintendoLayout:Bool = false;

	var remap:Map<Int, Int> = new Map();
	var reverse:Map<Int, Int> = new Map();

	public function new() {}

	public static function familyOf(gamepad:Gamepad):GamepadFamily
	{
		if (gamepad == null) return GENERIC;
		return switch (gamepad.type)
		{
			case XBOX360, XBOXONE: XBOX;
			case PS3, PS4, PS5: PLAYSTATION;
			case NINTENDO_SWITCH_PRO, NINTENDO_SWITCH_JOYCON_LEFT, NINTENDO_SWITCH_JOYCON_RIGHT, NINTENDO_SWITCH_JOYCON_PAIR, GAMECUBE: NINTENDO;
			case STEAM: STEAM;
			default: guessFamily(gamepad.name);
		}
	}

	static function guessFamily(name:String):GamepadFamily
	{
		if (name == null) return GENERIC;
		var lower:String = name.toLowerCase();
		if (lower.indexOf("xbox") != -1 || lower.indexOf("xinput") != -1) return XBOX;
		if (lower.indexOf("playstation") != -1 || lower.indexOf("dualshock") != -1 || lower.indexOf("dualsense") != -1 || lower.indexOf("ps4") != -1
			|| lower.indexOf("ps5") != -1) return PLAYSTATION;
		if (lower.indexOf("nintendo") != -1 || lower.indexOf("switch") != -1 || lower.indexOf("joy-con") != -1) return NINTENDO;
		if (lower.indexOf("steam") != -1) return STEAM;
		return GENERIC;
	}

	public static function buttonName(gamepad:Gamepad, button:GamepadButton):String
	{
		var label:GamepadButtonLabel = gamepad != null ? gamepad.getButtonLabel(button) : UNKNOWN;
		switch (label)
		{
			case A: return "A";
			case B: return "B";
			case X: return "X";
			case Y: return "Y";
			case CROSS: return "Cross";
			case CIRCLE: return "Circle";
			case SQUARE: return "Square";
			case TRIANGLE: return "Triangle";
			default:
		}

		var family:GamepadFamily = familyOf(gamepad);
		return switch (button)
		{
			case SOUTH: family == PLAYSTATION ? "Cross" : (family == NINTENDO ? "B" : "A");
			case EAST: family == PLAYSTATION ? "Circle" : (family == NINTENDO ? "A" : "B");
			case WEST: family == PLAYSTATION ? "Square" : (family == NINTENDO ? "Y" : "X");
			case NORTH: family == PLAYSTATION ? "Triangle" : (family == NINTENDO ? "X" : "Y");
			case BACK: family == PLAYSTATION ? "Share" : (family == NINTENDO ? "Minus" : "View");
			case START: family == PLAYSTATION ? "Options" : (family == NINTENDO ? "Plus" : "Menu");
			case GUIDE: family == PLAYSTATION ? "PS" : (family == NINTENDO ? "Home" : "Guide");
			case LEFT_SHOULDER: family == PLAYSTATION ? "L1" : (family == NINTENDO ? "L" : "LB");
			case RIGHT_SHOULDER: family == PLAYSTATION ? "R1" : (family == NINTENDO ? "R" : "RB");
			case LEFT_STICK: family == PLAYSTATION ? "L3" : "LS";
			case RIGHT_STICK: family == PLAYSTATION ? "R3" : "RS";
			case DPAD_UP: "Up";
			case DPAD_DOWN: "Down";
			case DPAD_LEFT: "Left";
			case DPAD_RIGHT: "Right";
			case TOUCHPAD: "Touchpad";
			case MISC1: family == NINTENDO ? "Capture" : (family == PLAYSTATION ? "Mic" : "Share");
			default: button.toString();
		}
	}

	public static function glyphKey(gamepad:Gamepad, button:GamepadButton):String
	{
		return familyOf(gamepad).toString() + "_" + buttonName(gamepad, button).toLowerCase();
	}

	public function map(physical:GamepadButton, logical:GamepadButton):Void
	{
		var old:Null<Int> = remap.get(physical);
		if (old != null) reverse.remove(old);
		var previous:Null<Int> = reverse.get(logical);
		if (previous != null) remap.remove(previous);
		if (physical == logical)
		{
			remap.remove(physical);
			reverse.remove(logical);
		}
		else
		{
			remap.set(physical, logical);
			reverse.set(logical, physical);
		}
		onChange.dispatch(this);
	}

	public function clearMappings():Void
	{
		remap.clear();
		reverse.clear();
		onChange.dispatch(this);
	}

	public function resolve(physical:GamepadButton):GamepadButton
	{
		var logical:Null<Int> = remap.get(physical);
		if (logical != null) return logical;
		if (nintendoLayout)
		{
			return switch (physical)
			{
				case SOUTH: EAST;
				case EAST: SOUTH;
				case WEST: NORTH;
				case NORTH: WEST;
				default: physical;
			}
		}
		return physical;
	}

	public function physicalFor(logical:GamepadButton):GamepadButton
	{
		var physical:Null<Int> = reverse.get(logical);
		return physical != null ? physical : logical;
	}

	public function shape(value:Float):Float
	{
		var magnitude:Float = Math.abs(value);
		var shaped:Float = switch (curve)
		{
			case QUADRATIC: magnitude * magnitude;
			case CUBIC: magnitude * magnitude * magnitude;
			case EXPONENT: Math.pow(magnitude, exponent);
			default: magnitude;
		}
		return Math.min(1, shaped * sensitivity) * (value < 0 ? -1 : 1);
	}

	public function stick(x:Float, y:Float, right:Bool = false):{x:Float, y:Float}
	{
		var length:Float = Math.sqrt(x * x + y * y);
		if (length <= innerDeadzone || length == 0) return {x: 0, y: 0};

		var scaled:Float = Math.min(1, (length - innerDeadzone) / Math.max(0.0001, outerDeadzone - innerDeadzone));
		var amount:Float = shape(scaled);
		var outX:Float = x / length * amount;
		var outY:Float = y / length * amount;

		if (right ? invertRightX : invertLeftX) outX = -outX;
		if (right ? invertRightY : invertLeftY) outY = -outY;
		return {x: outX, y: outY};
	}

	public function trigger(value:Float):Float
	{
		if (value <= triggerDeadzone) return 0;
		return Math.min(1, (value - triggerDeadzone) / Math.max(0.0001, 1 - triggerDeadzone));
	}

	public function readStick(gamepad:Gamepad, right:Bool = false):{x:Float, y:Float}
	{
		if (gamepad == null) return {x: 0, y: 0};
		var useRight:Bool = swapSticks ? !right : right;
		var x:Float = gamepad.getAxis(useRight ? RIGHT_X : LEFT_X);
		var y:Float = gamepad.getAxis(useRight ? RIGHT_Y : LEFT_Y);
		return stick(x, y, right);
	}

	public function readTrigger(gamepad:Gamepad, right:Bool = false):Float
	{
		if (gamepad == null) return 0;
		return trigger(gamepad.getAxis(right ? TRIGGER_RIGHT : TRIGGER_LEFT));
	}

	public function toJson():String
	{
		return Json.stringify({
			innerDeadzone: innerDeadzone,
			outerDeadzone: outerDeadzone,
			triggerDeadzone: triggerDeadzone,
			curve: (curve : Int),
			exponent: exponent,
			sensitivity: sensitivity,
			invertLeftX: invertLeftX,
			invertLeftY: invertLeftY,
			invertRightX: invertRightX,
			invertRightY: invertRightY,
			swapSticks: swapSticks,
			nintendoLayout: nintendoLayout,
			remap: [for (physical => logical in remap) [physical, logical]]
		});
	}

	public static function fromJson(content:String):GamepadProfile
	{
		var profile:GamepadProfile = new GamepadProfile();
		var data:Dynamic = null;
		try
		{
			data = Json.parse(content);
		}
		catch (e:Dynamic) {}
		if (data == null) return profile;

		if (data.innerDeadzone != null) profile.innerDeadzone = data.innerDeadzone;
		if (data.outerDeadzone != null) profile.outerDeadzone = data.outerDeadzone;
		if (data.triggerDeadzone != null) profile.triggerDeadzone = data.triggerDeadzone;
		if (data.curve != null) profile.curve = data.curve;
		if (data.exponent != null) profile.exponent = data.exponent;
		if (data.sensitivity != null) profile.sensitivity = data.sensitivity;
		profile.invertLeftX = data.invertLeftX == true;
		profile.invertLeftY = data.invertLeftY == true;
		profile.invertRightX = data.invertRightX == true;
		profile.invertRightY = data.invertRightY == true;
		profile.swapSticks = data.swapSticks == true;
		profile.nintendoLayout = data.nintendoLayout == true;
		if (data.remap != null) for (pair in (data.remap : Array<Array<Int>>))
			if (pair != null && pair.length == 2)
			{
				profile.remap.set(pair[0], pair[1]);
				profile.reverse.set(pair[1], pair[0]);
			}
		return profile;
	}
}
