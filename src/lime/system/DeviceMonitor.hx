package lime.system;

import lime.app.Application;
import lime.app.Event;
import lime.system.MobilePerformance.ThermalStatus;

class DeviceMonitor
{
	public static var onThermalChange(default, null):Event<ThermalStatus->Void> = new Event<ThermalStatus->Void>();
	public static var onPowerSaveChange(default, null):Event<Bool->Void> = new Event<Bool->Void>();
	public static var onBatteryChange(default, null):Event<Int->Void> = new Event<Int->Void>();
	public static var onChargingChange(default, null):Event<Bool->Void> = new Event<Bool->Void>();
	public static var onBatteryLow(default, null):Event<Int->Void> = new Event<Int->Void>();

	public static var interval:Float = 5;

	public static var running(default, null):Bool = false;

	public static var thermalStatus(default, null):ThermalStatus = UNKNOWN;
	public static var powerSaveMode(default, null):Bool = false;
	public static var batteryPercent(default, null):Int = -1;
	public static var charging(default, null):Bool = false;

	public static var overheating(get, never):Bool;

	static var elapsed:Float = 0;
	static var batteryWarned:Bool = false;
	static var listener:Null<Float->Void> = null;

	public static function start():Void
	{
		if (running) return;
		running = true;
		elapsed = 0;
		poll(false);
		var app:Null<Application> = Application.current;
		if (app != null)
		{
			listener = update;
			app.onUpdate.add(listener);
		}
	}

	public static function stop():Void
	{
		if (!running) return;
		running = false;
		var app:Null<Application> = Application.current;
		if (app != null && listener != null) app.onUpdate.remove(listener);
		listener = null;
	}

	public static function poll(dispatch:Bool = true):Void
	{
		var thermal:ThermalStatus = MobilePerformance.thermalStatus;
		if (thermal != thermalStatus)
		{
			thermalStatus = thermal;
			if (dispatch) onThermalChange.dispatch(thermal);
		}

		var saving:Bool = MobilePerformance.powerSaveMode;
		if (saving != powerSaveMode)
		{
			powerSaveMode = saving;
			if (dispatch) onPowerSaveChange.dispatch(saving);
		}

		var percent:Int = Battery.hasBattery ? Battery.percent : -1;
		if (percent != batteryPercent)
		{
			batteryPercent = percent;
			if (dispatch) onBatteryChange.dispatch(percent);
		}

		var plugged:Bool = Battery.charging;
		if (plugged != charging)
		{
			charging = plugged;
			if (plugged) batteryWarned = false;
			if (dispatch) onChargingChange.dispatch(plugged);
		}

		if (percent >= 0 && !plugged && percent <= Battery.lowThreshold)
		{
			if (!batteryWarned)
			{
				batteryWarned = true;
				if (dispatch) onBatteryLow.dispatch(percent);
			}
		}
		else if (percent > Battery.lowThreshold + 5)
		{
			batteryWarned = false;
		}
	}

	static function update(deltaTime:Float):Void
	{
		elapsed += deltaTime / 1000;
		if (elapsed < interval) return;
		elapsed = 0;
		poll(true);
	}

	static function get_overheating():Bool
	{
		return (thermalStatus : Int) >= (SEVERE : Int);
	}
}
