package lime.system;

import haxe.Timer;
import lime.app.Application;
import lime.app.Event;

class ScreenWake
{
	public static var onChange(default, null):Event<Bool->Void> = new Event<Bool->Void>();

	public static var active(get, never):Bool;
	public static var reasons(get, never):Array<String>;

	static var holds:Map<String, Float> = new Map();
	static var watching:Bool = false;
	static var applied:Bool = false;

	public static function keepOn(reason:String = "default", seconds:Float = 0):Void
	{
		holds.set(reason, seconds > 0 ? Timer.stamp() + seconds : 0);
		refresh();
	}

	public static function release(reason:String = "default"):Void
	{
		if (holds.remove(reason)) refresh();
	}

	public static function releaseAll():Void
	{
		holds.clear();
		refresh();
	}

	public static function isHeld(reason:String):Bool
	{
		return holds.exists(reason);
	}

	public static function refresh():Void
	{
		var now:Float = Timer.stamp();
		var expired:Array<String> = [];
		var timed:Bool = false;
		for (reason => until in holds)
		{
			if (until > 0 && until <= now) expired.push(reason);
			else if (until > 0) timed = true;
		}
		for (reason in expired)
			holds.remove(reason);

		var wanted:Bool = holds.keys().hasNext();
		if (wanted != applied)
		{
			applied = wanted;
			System.allowScreenTimeout = !wanted;
			onChange.dispatch(wanted);
		}

		if (timed) watch();
	}

	static function watch():Void
	{
		if (watching || Application.current == null) return;
		watching = true;
		Application.current.onUpdate.add(update);
	}

	static function update(_:Float):Void
	{
		var timed:Bool = false;
		var now:Float = Timer.stamp();
		for (until in holds)
		{
			if (until > 0)
			{
				timed = true;
				if (until <= now)
				{
					refresh();
					break;
				}
			}
		}

		if (!timed && watching)
		{
			watching = false;
			Application.current.onUpdate.remove(update);
		}
	}

	static function get_active():Bool
	{
		return applied;
	}

	static function get_reasons():Array<String>
	{
		return [for (reason in holds.keys()) reason];
	}
}
