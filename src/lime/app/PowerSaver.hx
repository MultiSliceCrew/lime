package lime.app;

import lime.system.DeviceMonitor;
import lime.ui.Window;

/**
	Saves battery by lowering the frame rate when it is not needed: while the window is minimized
	or in the background, on low battery, in the system's power saving mode, or when the device is hot.
	The frame rate goes back as soon as the reason is gone.

	```haxe
	PowerSaver.savingFrameRate = 30;
	PowerSaver.start();
	PowerSaver.onChange.add((saving, reason) -> trace('saving: $saving ($reason)'));
	```
**/
class PowerSaver
{
	/**
		Frame rate used while saving battery. `0` leaves the frame rate alone.
	**/
	public static var savingFrameRate:Float = 30;

	/**
		Frame rate used while the window is minimized or hidden. `0` leaves the frame rate alone.
	**/
	public static var backgroundFrameRate:Float = 10;

	/**
		Battery percent at or under which battery is saved while not charging.
	**/
	public static var lowBatteryPercent:Int = 15;

	/**
		Whether the system's power saving mode lowers the frame rate.
	**/
	public static var followPowerSaveMode:Bool = true;

	/**
		Whether a hot device lowers the frame rate.
	**/
	public static var followThermal:Bool = true;

	/**
		Whether the window being minimized, hidden or in another tab lowers the frame rate.
	**/
	public static var followBackground:Bool = true;

	/**
		Whether `start()` was called.
	**/
	public static var running(default, null):Bool = false;

	/**
		The reason the frame rate is lowered right now.
	**/
	public static var reason(default, null):PowerSaverReason = NONE;

	/**
		Dispatched when saving starts or stops, with the reason.
	**/
	public static var onChange(default, null):Event<Bool->PowerSaverReason->Void> = new Event<Bool->PowerSaverReason->Void>();

	@:noCompletion private static var normalFrameRate:Float = -1;
	@:noCompletion private static var windowHidden:Bool = false;
	@:noCompletion private static var window:Window;

	/**
		Starts watching the window and the device.
	**/
	public static function start(?target:Window):Void
	{
		if (running) return;

		window = target != null ? target : (Application.current != null ? Application.current.window : null);
		if (window == null) return;

		running = true;
		normalFrameRate = window.frameRate;

		window.onMinimize.add(onHidden);
		window.onHide.add(onHidden);
		window.onRestore.add(onShown);
		window.onShow.add(onShown);
		window.onFocusIn.add(onShown);

		#if (js && html5)
		lime.system.WebPlatform.init();
		lime.system.WebPlatform.onHiddenChange.add(onWebHidden);
		#end

		if (!DeviceMonitor.running) DeviceMonitor.start();
		DeviceMonitor.onBatteryChange.add(onDeviceChange);
		DeviceMonitor.onChargingChange.add(onDeviceBool);
		DeviceMonitor.onPowerSaveChange.add(onDeviceBool);
		DeviceMonitor.onThermalChange.add(onThermal);

		refresh();
	}

	/**
		Stops watching and puts the normal frame rate back.
	**/
	public static function stop():Void
	{
		if (!running) return;
		running = false;

		if (window != null)
		{
			window.onMinimize.remove(onHidden);
			window.onHide.remove(onHidden);
			window.onRestore.remove(onShown);
			window.onShow.remove(onShown);
			window.onFocusIn.remove(onShown);
		}

		#if (js && html5)
		lime.system.WebPlatform.onHiddenChange.remove(onWebHidden);
		#end

		DeviceMonitor.onBatteryChange.remove(onDeviceChange);
		DeviceMonitor.onChargingChange.remove(onDeviceBool);
		DeviceMonitor.onPowerSaveChange.remove(onDeviceBool);
		DeviceMonitor.onThermalChange.remove(onThermal);

		apply(NONE);
		window = null;
	}

	/**
		Tells the saver what the normal frame rate is, after the game changed it in its options.
	**/
	public static function setNormalFrameRate(value:Float):Void
	{
		normalFrameRate = value;
		refresh();
	}

	/**
		Checks every reason again and applies the frame rate.
	**/
	public static function refresh():Void
	{
		if (!running) return;
		apply(currentReason());
	}

	@:noCompletion private static function currentReason():PowerSaverReason
	{
		if (followBackground && windowHidden) return BACKGROUND;
		if (followThermal && DeviceMonitor.overheating) return THERMAL;
		if (followPowerSaveMode && DeviceMonitor.powerSaveMode) return POWER_SAVE_MODE;
		if (!DeviceMonitor.charging && DeviceMonitor.batteryPercent >= 0 && DeviceMonitor.batteryPercent <= lowBatteryPercent) return LOW_BATTERY;
		return NONE;
	}

	@:noCompletion private static function apply(next:PowerSaverReason):Void
	{
		if (window == null) return;

		if (reason == NONE && next != NONE) normalFrameRate = window.frameRate;

		var target:Float = normalFrameRate;
		if (next == BACKGROUND && backgroundFrameRate > 0) target = backgroundFrameRate;
		else if (next != NONE && next != BACKGROUND && savingFrameRate > 0) target = normalFrameRate > 0 ? Math.min(savingFrameRate, normalFrameRate) : savingFrameRate;
		if (target > 0 && window.frameRate != target) window.frameRate = target;

		if (next == reason) return;
		reason = next;
		onChange.dispatch(next != NONE, next);
	}

	@:noCompletion private static function onHidden():Void
	{
		windowHidden = true;
		refresh();
	}

	@:noCompletion private static function onShown():Void
	{
		windowHidden = false;
		refresh();
	}

	@:noCompletion private static function onWebHidden(value:Bool):Void
	{
		windowHidden = value;
		refresh();
	}

	@:noCompletion private static function onDeviceChange(_:Int):Void
	{
		refresh();
	}

	@:noCompletion private static function onDeviceBool(_:Bool):Void
	{
		refresh();
	}

	@:noCompletion private static function onThermal(_):Void
	{
		refresh();
	}
}

/**
	Why `PowerSaver` lowered the frame rate.
**/
enum abstract PowerSaverReason(String) to String
{
	var NONE = "none";
	var BACKGROUND = "background";
	var LOW_BATTERY = "lowBattery";
	var POWER_SAVE_MODE = "powerSaveMode";
	var THERMAL = "thermal";
}
