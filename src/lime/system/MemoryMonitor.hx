package lime.system;

import lime.app.Application;
import lime.app.Event;

class MemoryMonitor
{
	public static var onPressureChange(default, null):Event<MemoryPressure->Void> = new Event<MemoryPressure->Void>();
	public static var onSample(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();

	public static var interval:Float = 1;
	public static var moderateRatio:Float = 0.25;
	public static var highRatio:Float = 0.15;
	public static var criticalRatio:Float = 0.08;
	public static var lowMemoryHold:Float = 5;

	public static var running(default, null):Bool = false;
	public static var pressure(default, null):MemoryPressure = NORMAL;
	public static var available(default, null):Float = 0;
	public static var process(default, null):Float = 0;
	public static var peakProcess(default, null):Float = 0;
	public static var lowestAvailable(default, null):Float = 0;

	public static var total(get, never):Float;
	public static var supported(get, never):Bool;

	static var elapsed:Float = 0;
	static var lowMemoryUntil:Float = 0;
	static var listener:Null<Float->Void> = null;
	static var lowListener:Null<Void->Void> = null;

	public static function start():Void
	{
		if (running) return;
		running = true;
		elapsed = 0;
		poll();
		var app:Null<Application> = Application.current;
		if (app != null)
		{
			listener = update;
			app.onUpdate.add(listener);
		}
		lowListener = onLowMemory;
		Lifecycle.onLowMemory.add(lowListener);
	}

	public static function stop():Void
	{
		if (!running) return;
		running = false;
		var app:Null<Application> = Application.current;
		if (app != null && listener != null) app.onUpdate.remove(listener);
		if (lowListener != null) Lifecycle.onLowMemory.remove(lowListener);
		listener = null;
		lowListener = null;
	}

	public static function poll():MemoryPressure
	{
		available = Hardware.availableMemory;
		process = Hardware.processMemory;
		peakProcess = Math.max(peakProcess, Hardware.peakProcessMemory);
		if (available > 0 && (lowestAvailable <= 0 || available < lowestAvailable)) lowestAvailable = available;
		onSample.dispatch(available, process);
		setPressure(evaluate());
		return pressure;
	}

	public static function evaluate():MemoryPressure
	{
		if (System.getTimer() < lowMemoryUntil) return CRITICAL;
		var size:Float = total;
		if (size <= 0 || available <= 0) return NORMAL;
		var ratio:Float = available / size;
		if (ratio <= criticalRatio) return CRITICAL;
		if (ratio <= highRatio) return HIGH;
		if (ratio <= moderateRatio) return MODERATE;
		return NORMAL;
	}

	public static function canAllocate(bytes:Float, keepRatio:Float = -1):Bool
	{
		if (!supported) return true;
		var free:Float = Hardware.availableMemory;
		if (free <= 0) return true;
		var keep:Float = total * (keepRatio < 0 ? highRatio : keepRatio);
		return free - bytes > keep;
	}

	public static function headroom(keepRatio:Float = -1):Float
	{
		if (!supported) return Math.POSITIVE_INFINITY;
		var free:Float = Hardware.availableMemory;
		if (free <= 0) return Math.POSITIVE_INFINITY;
		return free - total * (keepRatio < 0 ? highRatio : keepRatio);
	}

	public static function report():String
	{
		return 'memory: ${pressure.toString()}, available ${Hardware.formatBytes(available)} of ${Hardware.formatBytes(total)}, process ${Hardware.formatBytes(process)} (peak ${Hardware.formatBytes(peakProcess)}), lowest available ${Hardware.formatBytes(lowestAvailable)}';
	}

	static function update(delta:Float):Void
	{
		elapsed += delta / 1000;
		if (elapsed < interval) return;
		elapsed = 0;
		poll();
	}

	static function onLowMemory():Void
	{
		lowMemoryUntil = System.getTimer() + lowMemoryHold * 1000;
		poll();
	}

	static function setPressure(value:MemoryPressure):Void
	{
		if (value == pressure) return;
		pressure = value;
		onPressureChange.dispatch(value);
	}

	static function get_total():Float
	{
		return Hardware.systemRAM * 1024.0 * 1024.0;
	}

	static function get_supported():Bool
	{
		return Hardware.systemRAM > 0 && Hardware.availableMemory > 0;
	}
}
