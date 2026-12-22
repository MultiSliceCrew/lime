package lime.system;

import haxe.Timer;
import lime.app.Application;
#if (android && !macro)
import lime.system.JNI;
#end

/**
	Tells Android how long each frame takes and how long it may take, so the system raises the processor speed as soon
	as frames get heavy and lowers it when they are light. Without this, phones notice a heavy moment a few frames late,
	which shows as stutter. Needs Android 12 and a device that supports it; elsewhere it does nothing.

	```haxe
	PerformanceHint.start(60);
	```
	Frames are measured on their own from there on. Call it from the game's main thread.
**/
class PerformanceHint
{
	/**
		Whether this device takes performance hints.
	**/
	public static var supported(get, never):Bool;

	/**
		Whether frames are being reported.
	**/
	public static var running(default, null):Bool = false;

	/**
		The frames per second to aim for. It can change while running.
	**/
	public static var framerate(default, set):Float = 60;

	/**
		How long the last frame took to update and draw, in milliseconds, without the wait for the screen.
	**/
	public static var lastWork(default, null):Float = 0;

	@:noCompletion private static var frameStart:Float = 0;
	@:noCompletion private static var attached:Bool = false;

	/**
		Starts reporting frames. Returns `false` when the device does not support it.
	**/
	public static function start(framerate:Float = 60):Bool
	{
		if (!(framerate > 0) || Application.current == null || Application.current.window == null) return false;
		@:bypassAccessor PerformanceHint.framerate = framerate;

		#if (android && !macro)
		running = call("start", "(F)Z", [1000 / framerate]) == true;
		#end

		if (running && !attached)
		{
			attached = true;
			Application.current.onUpdate.add(__onUpdate, false, 10000);
			Application.current.window.onRender.add(__onRender, false, -10000);
		}
		return running;
	}

	public static function stop():Void
	{
		if (attached)
		{
			attached = false;
			Application.current.onUpdate.remove(__onUpdate);
			if (Application.current.window != null) Application.current.window.onRender.remove(__onRender);
		}

		#if (android && !macro)
		if (running) call("stop", "()V", []);
		#end
		running = false;
		frameStart = 0;
	}

	@:noCompletion private static function __onUpdate(_):Void
	{
		frameStart = Timer.stamp();
	}

	@:noCompletion private static function __onRender(_):Void
	{
		if (frameStart <= 0) return;
		lastWork = (Timer.stamp() - frameStart) * 1000;
		frameStart = 0;

		// Loading screens and the time spent in the background say nothing about normal frames.
		if (!running || lastWork <= 0 || lastWork > 500) return;

		#if (android && !macro)
		call("report", "(F)V", [lastWork]);
		#end
	}

	#if (android && !macro)
	@:noCompletion private static var methods:Map<String, Dynamic> = new Map();

	@:noCompletion private static function call(name:String, signature:String, args:Array<Dynamic>):Dynamic
	{
		try
		{
			var method:Dynamic = methods.get(name);
			if (method == null)
			{
				method = JNI.createStaticMethod("org/haxe/lime/PerformanceHint", name, signature);
				methods.set(name, method);
			}
			return method == null ? null : Reflect.callMethod(null, method, args);
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
	#end

	@:noCompletion private static function get_supported():Bool
	{
		#if (android && !macro)
		return call("isSupported", "()Z", []) == true;
		#else
		return false;
		#end
	}

	@:noCompletion private static function set_framerate(value:Float):Float
	{
		if (!(value > 0) || value == framerate) return framerate;
		framerate = value;
		#if (android && !macro)
		if (running) call("setTarget", "(F)V", [1000 / value]);
		#end
		return value;
	}
}
