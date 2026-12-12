package lime.ui;

import haxe.Int64;

import lime._internal.backend.native.NativeCFFI;
import lime.app.Event;

enum abstract TouchDeviceType(Int) from Int to Int
{
	/**
	 * Invalid touch device.
	 */
	public var INVALID:Int = -1;

	/**
	 * Touch screen with window-relative coordinates.
	 */
	public var DIRECT:Int = 0;

	/**
	 * Trackpad with absolute device coordinates.
	 */
	public var INDIRECT_ABSOLUTE:Int = 1;

	/**
	 * Trackpad with screen cursor-relative coordinates.
	 */
	public var INDIRECT_RELATIVE:Int = 2;
}

@:access(lime._internal.backend.native.NativeCFFI)
class Touch
{
	public static var onCancel = new Event<Touch->Void>();
	public static var onEnd = new Event<Touch->Void>();
	public static var onMove = new Event<Touch->Void>();
	public static var onStart = new Event<Touch->Void>();

	public var device:Int;
	public var dx:Float;
	public var dy:Float;
	public var id:Int;
	public var pressure:Float;
	public var x:Float;
	public var y:Float;
	public var timestamp:Int64;

	/**
		Where and when this touch started. `x`, `y` and `timestamp` follow the finger, these stay at the first contact.
	**/
	public var startX:Float = 0;

	public var startY:Float = 0;

	public var startTimestamp:Int64 = 0;

	/**
		Milliseconds since this touch started, from the event timestamps.
	**/
	public var duration(get, never):Float;

	/**
		How many fingers are down right now.
	**/
	public static var activeCount(default, null):Int = 0;

	/**
		The most fingers that were down at once since the app started.
	**/
	public static var peakCount(default, null):Int = 0;

	@:noCompletion private static function __began(touch:Touch):Void
	{
		touch.startX = touch.x;
		touch.startY = touch.y;
		touch.startTimestamp = touch.timestamp;
		activeCount++;
		if (activeCount > peakCount) peakCount = activeCount;
	}

	@:noCompletion private static function __ended():Void
	{
		if (activeCount > 0) activeCount--;
	}

	@:noCompletion private inline function get_duration():Float
	{
		final difference:Int64 = timestamp - startTimestamp;
		var low:Float = difference.low;
		if (low < 0) low += 4294967296.0;
		return (difference.high * 4294967296.0 + low) / 1000000;
	}

	public function new(x:Float, y:Float, id:Int, dx:Float, dy:Float, pressure:Float, device:Int, ?timestamp:Int64)
	{
		this.x = x;
		this.y = y;
		this.id = id;
		this.dx = dx;
		this.dy = dy;
		this.pressure = pressure;
		this.device = device;
		this.timestamp = timestamp != null ? timestamp : 0;
	}

	public static function getDevices():Array<Int>
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_touch_get_devices();
		#else
		return null;
		#end
	}

	public static function getDeviceName(id:Int):Dynamic
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_touch_get_device_name(id);
		#else
		return null;
		#end
	}

	public static function getDeviceType(id:Int):TouchDeviceType
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_touch_get_device_type(id);
		#else
		return -1;
		#end
	}
}
