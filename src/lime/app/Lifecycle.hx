package lime.app;

import lime.ui.Window;

class Lifecycle
{
	public static var onBackground(default, null):Event<Void->Void> = new Event<Void->Void>();
	public static var onForeground(default, null):Event<Float->Void> = new Event<Float->Void>();
	public static var onLongAbsence(default, null):Event<Float->Void> = new Event<Float->Void>();

	public static var longAbsenceSeconds:Float = 30;

	public static var started(default, null):Bool = false;
	public static var inBackground(default, null):Bool = false;
	public static var backgroundCount(default, null):Int = 0;
	public static var lastAbsence(default, null):Float = 0;
	public static var totalAbsence(default, null):Float = 0;
	public static var foregroundTime(get, never):Float;
	public static var uptime(get, never):Float;

	static var startedAt:Float = 0;
	static var leftAt:Float = 0;
	static var window:Null<Window> = null;

	public static function start():Void
	{
		if (started) return;
		var app:Null<Application> = Application.current;
		if (app == null || app.window == null) return;
		started = true;
		startedAt = now();
		window = app.window;
		window.onDeactivate.add(leave);
		window.onMinimize.add(leave);
		window.onActivate.add(back);
		window.onRestore.add(back);
	}

	public static function stop():Void
	{
		if (!started) return;
		started = false;
		if (window != null)
		{
			window.onDeactivate.remove(leave);
			window.onMinimize.remove(leave);
			window.onActivate.remove(back);
			window.onRestore.remove(back);
		}
		window = null;
	}

	public static function report():String
	{
		return 'uptime ${Math.round(uptime)}s, in background $backgroundCount times for ${Math.round(totalAbsence)}s, last ${Math.round(lastAbsence * 10) / 10}s' + (inBackground ? ', now in background' : '');
	}

	static inline function now():Float
	{
		return Date.now().getTime() / 1000;
	}

	static function leave():Void
	{
		if (inBackground) return;
		inBackground = true;
		backgroundCount++;
		leftAt = now();
		onBackground.dispatch();
	}

	static function back():Void
	{
		if (!inBackground) return;
		inBackground = false;
		lastAbsence = Math.max(0, now() - leftAt);
		totalAbsence += lastAbsence;
		onForeground.dispatch(lastAbsence);
		if (lastAbsence >= longAbsenceSeconds) onLongAbsence.dispatch(lastAbsence);
	}

	static function get_uptime():Float
	{
		return started ? now() - startedAt : 0;
	}

	static function get_foregroundTime():Float
	{
		var away:Float = totalAbsence + (inBackground ? now() - leftAt : 0);
		return Math.max(0, uptime - away);
	}
}
