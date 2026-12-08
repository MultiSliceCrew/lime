package lime.utils;

import haxe.Timer;

class ProfileZone
{
	public var name(default, null):String;
	public var calls(default, null):Int = 0;
	public var totalMs(default, null):Float = 0;
	public var maxMs(default, null):Float = 0;
	public var minMs(default, null):Float = Math.POSITIVE_INFINITY;
	public var lastMs(default, null):Float = 0;
	public var averageMs(get, never):Float;

	@:allow(lime.utils.Profiler) var openStarts:Array<Float> = [];

	@:allow(lime.utils.Profiler)
	function new(name:String)
	{
		this.name = name;
	}

	@:allow(lime.utils.Profiler)
	function record(ms:Float):Void
	{
		calls++;
		totalMs += ms;
		lastMs = ms;
		if (ms > maxMs) maxMs = ms;
		if (ms < minMs) minMs = ms;
	}

	@:allow(lime.utils.Profiler)
	function clear():Void
	{
		calls = 0;
		totalMs = maxMs = lastMs = 0;
		minMs = Math.POSITIVE_INFINITY;
	}

	inline function get_averageMs():Float
	{
		return calls > 0 ? totalMs / calls : 0;
	}
}

class Profiler
{
	public static var enabled:Bool = true;
	public static var onSlowZone:Null<ProfileZone->Float->Void> = null;
	public static var slowThresholdMs:Float = 0;

	static var zones:Map<String, ProfileZone> = new Map();
	static var order:Array<String> = [];
	static var marks:Map<String, Float> = new Map();

	public static function begin(name:String):Void
	{
		if (!enabled) return;
		zone(name).openStarts.push(Timer.stamp());
	}

	public static function end(name:String):Float
	{
		if (!enabled) return 0;
		final target:Null<ProfileZone> = zones.get(name);
		if (target == null || target.openStarts.length == 0) return 0;
		final ms:Float = (Timer.stamp() - target.openStarts.pop()) * 1000;
		target.record(ms);
		if (onSlowZone != null && slowThresholdMs > 0 && ms >= slowThresholdMs) onSlowZone(target, ms);
		return ms;
	}

	public static inline function measure<T>(name:String, work:Void->T):T
	{
		begin(name);
		final result:T = work();
		end(name);
		return result;
	}

	public static function run(name:String, work:Void->Void):Float
	{
		begin(name);
		work();
		return end(name);
	}

	public static function mark(name:String):Void
	{
		marks.set(name, Timer.stamp());
	}

	public static function since(name:String):Float
	{
		final start:Null<Float> = marks.get(name);
		return start == null ? -1 : (Timer.stamp() - start) * 1000;
	}

	public static function get(name:String):Null<ProfileZone>
	{
		return zones.get(name);
	}

	public static function list(sortByTotal:Bool = true):Array<ProfileZone>
	{
		final result:Array<ProfileZone> = [for (name in order) zones.get(name)];
		if (sortByTotal) result.sort((a, b) -> a.totalMs < b.totalMs ? 1 : (a.totalMs > b.totalMs ? -1 : 0));
		return result;
	}

	public static function report(limit:Int = 20):String
	{
		final lines:Array<String> = ["zone | calls | total ms | avg ms | max ms"];
		var count:Int = 0;
		for (entry in list())
		{
			if (entry.calls == 0) continue;
			if (count++ >= limit) break;
			lines.push('${entry.name} | ${entry.calls} | ${round(entry.totalMs)} | ${round(entry.averageMs)} | ${round(entry.maxMs)}');
		}
		return lines.join("\n");
	}

	public static function reset(?name:String):Void
	{
		if (name != null)
		{
			final target:Null<ProfileZone> = zones.get(name);
			if (target != null) target.clear();
			return;
		}
		for (entry in zones) entry.clear();
		marks.clear();
	}

	static function zone(name:String):ProfileZone
	{
		var target:Null<ProfileZone> = zones.get(name);
		if (target == null)
		{
			target = new ProfileZone(name);
			zones.set(name, target);
			order.push(name);
		}
		return target;
	}

	static inline function round(value:Float):Float
	{
		return Math.round(value * 100) / 100;
	}
}
