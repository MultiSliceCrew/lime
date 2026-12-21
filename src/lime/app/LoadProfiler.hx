package lime.app;

import haxe.Timer;

/**
	Measures how long the game takes to start and to load things, so slow steps are easy to find.

	```haxe
	LoadProfiler.begin("assets");
	loadAssets();
	LoadProfiler.end("assets");
	LoadProfiler.mark("title screen");
	trace(LoadProfiler.report());
	```
**/
class LoadProfiler
{
	/**
		Whether steps are recorded.
	**/
	public static var enabled:Bool = true;

	/**
		Steps longer than this, in milliseconds, are sent to `onSlowStep`.
	**/
	public static var slowStepMs:Float = 500;

	/**
		Dispatched when a step took longer than `slowStepMs`, with its name and time in milliseconds.
	**/
	public static var onSlowStep(default, null):Event<String->Float->Void> = new Event<String->Float->Void>();

	/**
		Every finished step, oldest first.
	**/
	public static var steps(default, null):Array<LoadStep> = [];

	/**
		Every mark, oldest first: a name and the milliseconds since the game started.
	**/
	public static var marks(default, null):Array<LoadStep> = [];

	@:noCompletion private static var startStamp:Float = Timer.stamp();
	@:noCompletion private static var open:Map<String, Float> = new Map();

	/**
		Milliseconds since the game started.
	**/
	public static var sinceStart(get, never):Float;

	/**
		Starts timing a step. Steps can overlap and be nested.
	**/
	public static function begin(name:String):Void
	{
		if (!enabled) return;
		open.set(name, Timer.stamp());
	}

	/**
		Stops timing a step.
		@return The time of the step in milliseconds, or `-1` when it was not started.
	**/
	public static function end(name:String):Float
	{
		if (!enabled || !open.exists(name)) return -1;

		var started = open.get(name);
		open.remove(name);

		var milliseconds = (Timer.stamp() - started) * 1000;
		steps.push(new LoadStep(name, milliseconds, (started - startStamp) * 1000));
		if (steps.length > 500) steps.shift();

		if (milliseconds >= slowStepMs) onSlowStep.dispatch(name, milliseconds);
		return milliseconds;
	}

	/**
		Times a function as one step.
	**/
	public static function measure<T>(name:String, work:Void->T):T
	{
		begin(name);
		var result = work();
		end(name);
		return result;
	}

	/**
		Records a moment, like the first frame of the title screen.
	**/
	public static function mark(name:String):Void
	{
		if (!enabled) return;
		var now = sinceStart;
		marks.push(new LoadStep(name, now, now));
		if (marks.length > 200) marks.shift();
	}

	/**
		The slowest steps, slowest first.
	**/
	public static function slowest(count:Int = 5):Array<LoadStep>
	{
		var sorted = steps.copy();
		sorted.sort(function(a, b) return a.milliseconds < b.milliseconds ? 1 : (a.milliseconds > b.milliseconds ? -1 : 0));
		if (sorted.length > count) sorted.resize(count);
		return sorted;
	}

	/**
		Total time of every step with this name, in milliseconds.
	**/
	public static function total(name:String):Float
	{
		var sum = 0.0;
		for (step in steps)
			if (step.name == name) sum += step.milliseconds;
		return sum;
	}

	/**
		Forgets every step and mark.
	**/
	public static function clear():Void
	{
		steps = [];
		marks = [];
		open = new Map();
	}

	/**
		A short text with the marks and the slowest steps.
	**/
	public static function report(count:Int = 8):String
	{
		var buffer = new StringBuf();
		buffer.add('Since start: ${round(sinceStart)} ms\n');
		for (entry in marks)
			buffer.add('  @ ${entry.name}: ${round(entry.startMs)} ms\n');
		for (entry in slowest(count))
			buffer.add('  ${entry.name}: ${round(entry.milliseconds)} ms\n');
		return buffer.toString();
	}

	@:noCompletion private static function round(value:Float):Float
	{
		return Math.round(value * 10) / 10;
	}

	@:noCompletion private static function get_sinceStart():Float
	{
		return (Timer.stamp() - startStamp) * 1000;
	}
}

/**
	One step or mark recorded by `LoadProfiler`.
**/
class LoadStep
{
	public var name(default, null):String;
	public var milliseconds(default, null):Float;
	public var startMs(default, null):Float;

	public function new(name:String, milliseconds:Float, startMs:Float)
	{
		this.name = name;
		this.milliseconds = milliseconds;
		this.startMs = startMs;
	}
}
