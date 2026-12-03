package lime.ui;

#if android
import lime.system.JNI;
#end

enum abstract HapticEffect(Int) from Int to Int
{
	var CLICK = 0;
	var DOUBLE_CLICK = 1;
	var TICK = 2;
	var HEAVY_CLICK = 5;
}

class Haptic
{
	public static var enabled:Bool = true;

	public static var intensity:Float = 1;

	public static var supported(get, never):Bool;

	public static var hasAmplitudeControl(get, never):Bool;

	#if android
	@:noCompletion private static var methods:Map<String, Dynamic> = [];

	@:noCompletion private static function method(name:String, signature:String):Null<Dynamic>
	{
		final key = name + signature;
		if (!methods.exists(key))
		{
			try
			{
				methods.set(key, JNI.createStaticMethod("org/haxe/lime/GameActivity", name, signature));
			}
			catch (e:Dynamic)
			{
				methods.set(key, null);
			}
		}
		return methods.get(key);
	}
	#end

	@:noCompletion private static function get_supported():Bool
	{
		#if android
		final fn = method("hasVibrator", "()Z");
		return fn != null && fn();
		#elseif (js && html5)
		return untyped js.Browser.navigator.vibrate != null;
		#else
		return false;
		#end
	}

	@:noCompletion private static function get_hasAmplitudeControl():Bool
	{
		#if android
		final fn = method("hasAmplitudeControl", "()Z");
		return fn != null && fn();
		#else
		return false;
		#end
	}

	public static function vibrate(duration:Float, amplitude:Float = 1):Void
	{
		if (!enabled || duration <= 0)
			return;
		final strength = clamp(amplitude * intensity);
		if (strength <= 0)
			return;
		#if android
		final fn = method("vibrate", "(II)V");
		if (fn != null)
			fn(Math.round(duration * 1000), Math.max(1, Math.round(strength * 255)));
		#elseif (js && html5)
		vibrateBrowser([Math.round(duration * 1000)]);
		#end
	}

	public static function vibratePattern(durations:Array<Float>, ?amplitudes:Array<Float>, repeat:Int = -1):Void
	{
		if (!enabled || durations == null || durations.length == 0)
			return;
		#if android
		final timings:Array<Int> = [0];
		final values:Array<Int> = [0];
		for (i in 0...durations.length)
		{
			timings.push(Math.round(Math.max(0, durations[i]) * 1000));
			final a = amplitudes != null && i < amplitudes.length ? amplitudes[i] : 1;
			values.push(Math.round(clamp(a * intensity) * 255));
		}
		final fn = method("vibratePattern", "([I[II)V");
		if (fn != null)
			fn(timings, values, repeat < 0 ? -1 : repeat + 1);
		#elseif (js && html5)
		final pattern:Array<Int> = [];
		for (i in 0...durations.length)
		{
			final a = amplitudes != null && i < amplitudes.length ? amplitudes[i] : 1;
			pattern.push(clamp(a * intensity) > 0 ? Math.round(durations[i] * 1000) : 0);
			pattern.push(0);
		}
		vibrateBrowser(pattern);
		#end
	}

	public static function effect(effect:HapticEffect):Void
	{
		if (!enabled || intensity <= 0)
			return;
		#if android
		final fn = method("vibrateEffect", "(I)V");
		if (fn != null)
			fn((effect : Int));
		#elseif (js && html5)
		vibrateBrowser(switch (effect)
		{
			case DOUBLE_CLICK: [15, 60, 15];
			case TICK: [8];
			case HEAVY_CLICK: [30];
			default: [15];
		});
		#end
	}

	public static function cancel():Void
	{
		#if android
		final fn = method("cancelVibration", "()V");
		if (fn != null)
			fn();
		#elseif (js && html5)
		vibrateBrowser([0]);
		#end
	}

	@:noCompletion private static inline function clamp(value:Float):Float
	{
		return value < 0 ? 0 : (value > 1 ? 1 : value);
	}

	#if (js && html5)
	@:noCompletion private static function vibrateBrowser(pattern:Array<Int>):Void
	{
		try
		{
			final navigator:Dynamic = js.Browser.navigator;
			if (navigator.vibrate != null)
				navigator.vibrate(pattern);
		}
		catch (e:Dynamic) {}
	}
	#end
}
