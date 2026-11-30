package lime.system;

import lime.app.Application;
import lime.app.Event;

#if !lime_debug
@:fileXml('tags="haxe,release"')
@:noDebug
#end
@:access(lime.app.Application)
class Lifecycle
{
	public static var onLowMemory(default, null):Event<Void->Void> = new Event<Void->Void>();
	public static var onBackground(default, null):Event<Void->Void> = new Event<Void->Void>();
	public static var onForeground(default, null):Event<Float->Void> = new Event<Float->Void>();
	public static var onTerminate(default, null):Event<Void->Void> = new Event<Void->Void>();

	public static var inBackground(default, null):Bool = false;
	public static var backgroundCount(default, null):Int = 0;
	public static var lowMemoryCount(default, null):Int = 0;
	public static var lastBackgroundDuration(default, null):Float = 0;

	public static var keepAudioInBackground:Bool = #if lime_keep_audio_in_background true #else false #end;
	public static var keepTimersInBackground:Bool = #if lime_keep_timers_in_background true #else false #end;
	public static var backButtonMinimizes:Bool = #if lime_no_back_minimize false #else true #end;
	public static var exitOnTerminate:Bool = #if lime_no_exit_on_terminate false #else true #end;
	public static var collectOnLowMemory:Bool = #if lime_no_low_memory_gc false #else true #end;

	public static var runInBackground(get, never):Bool;

	static var backgroundStart:Float = -1;
	static var terminated:Bool = false;

	public static inline function get_runInBackground():Bool
	{
		return #if lime_run_in_background true #else false #end;
	}

	public static function backgroundTime():Float
	{
		if (!inBackground || backgroundStart < 0) return 0;
		return (System.getTimer() - backgroundStart) / 1000;
	}

	@:noCompletion
	public static function __applyHints():Void
	{
		#if (android && lime_run_in_background)
		System.setHint("SDL_ANDROID_BLOCK_ON_PAUSE", "0");
		#end
	}

	@:noCompletion
	public static function __lowMemory():Void
	{
		lowMemoryCount++;
		onLowMemory.dispatch();
		if (collectOnLowMemory)
		{
			#if cpp
			cpp.vm.Gc.run(true);
			cpp.vm.Gc.compact();
			#elseif hl
			hl.Gc.major();
			#end
		}
	}

	@:noCompletion
	public static function __background():Void
	{
		if (inBackground) return;
		inBackground = true;
		backgroundCount++;
		backgroundStart = System.getTimer();
		onBackground.dispatch();
	}

	@:noCompletion
	public static function __foreground():Void
	{
		if (!inBackground) return;
		inBackground = false;
		lastBackgroundDuration = backgroundStart < 0 ? 0 : (System.getTimer() - backgroundStart) / 1000;
		backgroundStart = -1;
		onForeground.dispatch(lastBackgroundDuration);
	}

	@:noCompletion
	public static function __terminate():Void
	{
		if (terminated) return;
		terminated = true;
		onTerminate.dispatch();
		#if ios
		if (exitOnTerminate && Application.current != null) Application.current.onExit.dispatch(0);
		#end
	}
}
