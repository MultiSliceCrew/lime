package lime.app;

/**
	Smooths the time between frames so movement does not stutter.
	Single slow frames are capped, small timer noise is averaged out, and times close to a whole number
	of screen refreshes are snapped to it, so a 60 Hz screen gives steady 16.67 ms steps.

	```haxe
	var step = FramePacing.smooth(rawElapsedMs);
	```
	Or let it follow the application and read `FramePacing.elapsed` every frame:
	```haxe
	FramePacing.start();
	```
**/
class FramePacing
{
	/**
		The smoothed time of the last frame, in milliseconds.
	**/
	public static var elapsed(default, null):Float = 1000 / 60;

	/**
		The raw time of the last frame, in milliseconds.
	**/
	public static var rawElapsed(default, null):Float = 1000 / 60;

	/**
		Longest frame time given to the game, in milliseconds. Longer frames, like after loading, are cut to this.
	**/
	public static var maxElapsed:Float = 100;

	/**
		How many frames are averaged. `1` turns averaging off.
	**/
	public static var averageFrames:Int = 4;

	/**
		Refresh rate used for snapping, in hertz. `0` uses the screen of the main window.
	**/
	public static var refreshRate:Float = 0;

	/**
		How close a frame time has to be to a whole number of refreshes to be snapped, as a fraction.
	**/
	public static var snapTolerance:Float = 0.06;

	/**
		Whether snapping to refreshes is used.
	**/
	public static var snap:Bool = true;

	/**
		Frames whose raw time was more than twice the average. A rough sign of stutter.
	**/
	public static var spikes(default, null):Int = 0;

	/**
		Whether `start()` was called.
	**/
	public static var running(default, null):Bool = false;

	@:noCompletion private static var history:Array<Float> = [];
	@:noCompletion private static var leftover:Float = 0;

	/**
		Smooths one frame time and returns the smoothed value.
		@param milliseconds The raw time since the last frame.
	**/
	public static function smooth(milliseconds:Float):Float
	{
		if (!Math.isFinite(milliseconds) || milliseconds < 0) milliseconds = 0;
		rawElapsed = milliseconds;

		var average = averageOf();
		if (history.length >= 3 && milliseconds > average * 2) spikes++;

		var value = Math.min(milliseconds, maxElapsed);

		history.push(value);
		var size = averageFrames < 1 ? 1 : averageFrames;
		while (history.length > size)
			history.shift();

		value = averageOf();

		if (snap)
		{
			var rate = refreshRate > 0 ? refreshRate : screenRefreshRate();
			if (rate > 0)
			{
				var interval = 1000 / rate;
				var withLeftover = value + leftover;
				var count = Math.round(withLeftover / interval);
				if (count >= 1 && Math.abs(withLeftover - count * interval) <= interval * snapTolerance * count)
				{
					var snapped = count * interval;
					leftover = withLeftover - snapped;
					value = snapped;
				}
				else
				{
					leftover = 0;
				}
			}
		}

		return elapsed = value;
	}

	/**
		Forgets the past frames, like after a long load or a pause.
	**/
	public static function reset():Void
	{
		history = [];
		leftover = 0;
		spikes = 0;
	}

	/**
		Smooths every frame of the application, so `elapsed` is always up to date.
	**/
	public static function start():Void
	{
		if (running || Application.current == null) return;
		running = true;
		Application.current.onUpdate.add(onUpdate);
	}

	/**
		Stops following the application.
	**/
	public static function stop():Void
	{
		if (!running) return;
		running = false;
		if (Application.current != null) Application.current.onUpdate.remove(onUpdate);
	}

	@:noCompletion private static function onUpdate(deltaTime:Float):Void
	{
		smooth(deltaTime);
	}

	@:noCompletion private static function averageOf():Float
	{
		if (history.length == 0) return elapsed;
		var total = 0.0;
		for (value in history)
			total += value;
		return total / history.length;
	}

	@:noCompletion private static function screenRefreshRate():Float
	{
		var app = Application.current;
		if (app == null || app.window == null) return 0;
		return app.window.refreshRate;
	}
}
