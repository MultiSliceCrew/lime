package lime.utils;

import haxe.Timer;

class RateLimit
{
	public static function debounce(callback:Void->Void, milliseconds:Int):Debounced
	{
		return new Debounced(callback, milliseconds);
	}

	public static function throttle(callback:Void->Void, milliseconds:Int, trailing:Bool = true):Throttled
	{
		return new Throttled(callback, milliseconds, trailing);
	}
}

class Debounced
{
	public var milliseconds:Int;
	public var pending(get, never):Bool;

	var callback:Void->Void;
	var timer:Null<Timer> = null;

	public function new(callback:Void->Void, milliseconds:Int)
	{
		this.callback = callback;
		this.milliseconds = milliseconds;
	}

	public function call():Void
	{
		cancel();
		timer = Timer.delay(fire, milliseconds);
	}

	public function flush():Void
	{
		if (timer == null) return;
		fire();
	}

	public function cancel():Void
	{
		if (timer == null) return;
		timer.stop();
		timer = null;
	}

	function fire():Void
	{
		cancel();
		callback();
	}

	inline function get_pending():Bool
	{
		return timer != null;
	}
}

class Throttled
{
	public var milliseconds:Int;
	public var trailing:Bool;

	var callback:Void->Void;
	var last:Float = -1;
	var timer:Null<Timer> = null;

	public function new(callback:Void->Void, milliseconds:Int, trailing:Bool = true)
	{
		this.callback = callback;
		this.milliseconds = milliseconds;
		this.trailing = trailing;
	}

	public function call():Bool
	{
		final now:Float = Timer.stamp() * 1000;
		final wait:Float = last < 0 ? 0 : milliseconds - (now - last);
		if (wait <= 0)
		{
			cancel();
			last = now;
			callback();
			return true;
		}
		if (trailing && timer == null) timer = Timer.delay(() ->
		{
			timer = null;
			last = Timer.stamp() * 1000;
			callback();
		}, Std.int(Math.ceil(wait)));
		return false;
	}

	public function cancel():Void
	{
		if (timer == null) return;
		timer.stop();
		timer = null;
	}

	public function reset():Void
	{
		cancel();
		last = -1;
	}
}
