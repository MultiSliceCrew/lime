package lime.system;

import haxe.ds.Vector;
import lime.app.Application;
import lime.app.Event;

class FrameStats
{
	public static var onHitch(default, null):Event<Float->Void> = new Event<Float->Void>();
	public static var onFrameRateDrop(default, null):Event<Float->Void> = new Event<Float->Void>();

	public static var capacity(default, null):Int = 600;
	public static var hitchFactor:Float = 2.5;
	public static var hitchMinMs:Float = 50;
	public static var dropRatio:Float = 0.8;
	public static var dropHoldSeconds:Float = 2;

	public static var running(default, null):Bool = false;
	public static var frames(default, null):Int = 0;
	public static var hitches(default, null):Int = 0;
	public static var worstMs(default, null):Float = 0;
	public static var lastMs(default, null):Float = 0;
	public static var targetFps(get, never):Float;
	public static var averageMs(get, never):Float;
	public static var averageFps(get, never):Float;
	public static var low1(get, never):Float;
	public static var low01(get, never):Float;

	static var samples:Vector<Float> = new Vector<Float>(600);
	static var count:Int = 0;
	static var cursor:Int = 0;
	static var sum:Float = 0;
	static var lowTime:Float = 0;
	static var dropping:Bool = false;
	static var listener:Null<Float->Void> = null;

	public static function start(?sampleCapacity:Int):Void
	{
		if (sampleCapacity != null && sampleCapacity > 0 && sampleCapacity != capacity)
		{
			capacity = sampleCapacity;
			samples = new Vector<Float>(capacity);
		}
		reset();
		if (running) return;
		var app:Null<Application> = Application.current;
		if (app == null) return;
		running = true;
		listener = add;
		app.onUpdate.add(listener);
	}

	public static function stop():Void
	{
		if (!running) return;
		running = false;
		var app:Null<Application> = Application.current;
		if (app != null && listener != null) app.onUpdate.remove(listener);
		listener = null;
	}

	public static function reset():Void
	{
		count = 0;
		cursor = 0;
		sum = 0;
		frames = 0;
		hitches = 0;
		worstMs = 0;
		lastMs = 0;
		lowTime = 0;
		dropping = false;
	}

	public static function add(deltaMs:Float):Void
	{
		if (deltaMs <= 0 || Math.isNaN(deltaMs)) return;
		var average:Float = count > 0 ? sum / count : deltaMs;
		if (count == capacity) sum -= samples[cursor];
		else count++;
		samples[cursor] = deltaMs;
		sum += deltaMs;
		cursor = (cursor + 1) % capacity;
		frames++;
		lastMs = deltaMs;
		if (deltaMs > worstMs) worstMs = deltaMs;

		if (count > 10 && deltaMs >= hitchMinMs && deltaMs >= average * hitchFactor)
		{
			hitches++;
			onHitch.dispatch(deltaMs);
		}

		var target:Float = targetFps;
		if (target <= 0) return;
		var fps:Float = 1000 / deltaMs;
		if (fps < target * dropRatio)
		{
			lowTime += deltaMs / 1000;
			if (!dropping && lowTime >= dropHoldSeconds)
			{
				dropping = true;
				onFrameRateDrop.dispatch(averageFps);
			}
		}
		else
		{
			lowTime = Math.max(0, lowTime - deltaMs / 1000);
			if (lowTime <= 0) dropping = false;
		}
	}

	public static function percentileMs(percent:Float):Float
	{
		if (count == 0) return 0;
		var sorted:Array<Float> = sortedSamples();
		var index:Int = Std.int(Math.min(count - 1, Math.max(0, Math.ceil(percent / 100 * count) - 1)));
		return sorted[index];
	}

	public static function lowFps(percent:Float):Float
	{
		if (count == 0) return 0;
		var sorted:Array<Float> = sortedSamples();
		var take:Int = Std.int(Math.max(1, Math.floor(count * percent / 100)));
		var total:Float = 0;
		for (i in 0...take)
			total += sorted[count - 1 - i];
		return total > 0 ? 1000 / (total / take) : 0;
	}

	public static function jitterMs():Float
	{
		if (count < 2) return 0;
		var mean:Float = sum / count;
		var variance:Float = 0;
		for (i in 0...count)
		{
			var diff:Float = samples[i] - mean;
			variance += diff * diff;
		}
		return Math.sqrt(variance / count);
	}

	public static function history(?limit:Int):Array<Float>
	{
		var take:Int = limit == null ? count : Std.int(Math.min(count, Math.max(0, limit)));
		var result:Array<Float> = [];
		var start:Int = (cursor - take + capacity) % capacity;
		for (i in 0...take)
			result.push(samples[(start + i) % capacity]);
		return result;
	}

	public static function report():String
	{
		return 'fps ${round(averageFps)} (target ${round(targetFps)}), 1% low ${round(low1)}, 0.1% low ${round(low01)}, avg ${round(averageMs)}ms, p99 ${round(percentileMs(99))}ms, worst ${round(worstMs)}ms, jitter ${round(jitterMs())}ms, hitches $hitches in $frames frames';
	}

	static function sortedSamples():Array<Float>
	{
		var result:Array<Float> = [for (i in 0...count) samples[i]];
		result.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		return result;
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 10) / 10;
	}

	static function get_targetFps():Float
	{
		var app:Null<Application> = Application.current;
		if (app == null || app.window == null) return 0;
		return app.window.frameRate;
	}

	static function get_averageMs():Float
	{
		return count > 0 ? sum / count : 0;
	}

	static function get_averageFps():Float
	{
		var average:Float = averageMs;
		return average > 0 ? 1000 / average : 0;
	}

	static function get_low1():Float
	{
		return lowFps(1);
	}

	static function get_low01():Float
	{
		return lowFps(0.1);
	}
}
