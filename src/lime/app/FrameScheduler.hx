package lime.app;

import haxe.Timer;

@:allow(lime.app.FrameScheduler)
class ScheduledTask
{
	public var label(default, null):String;
	public var priority(default, null):Int;
	public var done(default, null):Bool = false;
	public var cancelled(default, null):Bool = false;
	public var steps(default, null):Int = 0;
	public var total(default, null):Int;
	public var spentMs(default, null):Float = 0;
	public var onComplete(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onError(default, null):Event<Dynamic->Void> = new Event<Dynamic->Void>();
	public var progress(get, never):Float;

	@:allow(lime.app.FrameScheduler) var step:Void->Bool;
	@:allow(lime.app.FrameScheduler) var order:Int;
	@:allow(lime.app.FrameScheduler) var readyFrame:Int = 0;

	@:allow(lime.app.FrameScheduler)
	function new(step:Void->Bool, priority:Int, label:String, total:Int, order:Int)
	{
		this.step = step;
		this.priority = priority;
		this.label = label;
		this.total = total;
		this.order = order;
	}

	function get_progress():Float
	{
		if (done) return 1;
		if (total <= 0) return 0;
		return Math.min(1, steps / total);
	}

	public function cancel():Void
	{
		if (done) return;
		cancelled = true;
		done = true;
	}

	public function future():Future<Bool>
	{
		var promise = new Promise<Bool>();
		if (done)
		{
			promise.complete(!cancelled);
			return promise.future;
		}
		onComplete.add(function() promise.complete(!cancelled));
		onError.add(function(error:Dynamic) promise.error(error));
		return promise.future;
	}

	@:allow(lime.app.FrameScheduler)
	function finish():Void
	{
		done = true;
		onComplete.dispatch();
	}
}

class FrameScheduler
{
	public static var budgetMs:Float = 4;
	public static var minBudgetMs:Float = 1;
	public static var adaptive:Bool = true;
	public static var paused:Bool = false;
	public static var lastSpentMs(default, null):Float = 0;
	public static var lastSteps(default, null):Int = 0;
	public static var pending(get, never):Int;
	public static var onIdle(default, null):Event<Void->Void> = new Event<Void->Void>();

	static var tasks:Array<ScheduledTask> = [];
	static var frame:Int = 0;
	static var nextOrder:Int = 0;
	static var listener:Null<Float->Void> = null;
	static var wasBusy:Bool = false;

	public static function add(step:Void->Bool, priority:Int = 0, ?label:String, total:Int = 0):ScheduledTask
	{
		var task = new ScheduledTask(step, priority, label ?? 'task', total, nextOrder++);
		task.readyFrame = frame;
		tasks.push(task);
		tasks.sort(compare);
		attach();
		return task;
	}

	public static function each<T>(items:Array<T>, work:T->Void, priority:Int = 0, ?label:String):ScheduledTask
	{
		var index:Int = 0;
		return add(function():Bool
		{
			if (index >= items.length) return true;
			work(items[index++]);
			return index >= items.length;
		}, priority, label, items.length);
	}

	public static function range(count:Int, work:Int->Void, priority:Int = 0, ?label:String):ScheduledTask
	{
		var index:Int = 0;
		return add(function():Bool
		{
			if (index >= count) return true;
			work(index++);
			return index >= count;
		}, priority, label, count);
	}

	public static function nextFrame(callback:Void->Void, priority:Int = 0):ScheduledTask
	{
		return delayFrames(1, callback, priority);
	}

	public static function delayFrames(frames:Int, callback:Void->Void, priority:Int = 0):ScheduledTask
	{
		var task = add(function():Bool
		{
			callback();
			return true;
		}, priority, 'delay', 1);
		task.readyFrame = frame + (frames < 0 ? 0 : frames);
		return task;
	}

	public static function cancelAll(?label:String):Int
	{
		var count:Int = 0;
		for (task in tasks)
		{
			if (label != null && task.label != label) continue;
			task.cancel();
			count++;
		}
		tasks = [for (task in tasks) if (!task.done) task];
		return count;
	}

	public static function flush(?limitMs:Float):Void
	{
		var start:Float = Timer.stamp();
		var limit:Float = limitMs ?? Math.POSITIVE_INFINITY;
		while (tasks.length > 0 && (Timer.stamp() - start) * 1000 < limit)
		{
			for (task in tasks)
				task.readyFrame = 0;
			if (runOnce(limit - (Timer.stamp() - start) * 1000) == 0) break;
		}
	}

	static function compare(a:ScheduledTask, b:ScheduledTask):Int
	{
		if (a.priority != b.priority) return b.priority - a.priority;
		return a.order - b.order;
	}

	static function attach():Void
	{
		if (listener != null) return;
		var app:Null<Application> = Application.current;
		if (app == null) return;
		listener = update;
		app.onUpdate.add(listener);
	}

	static function detach():Void
	{
		var app:Null<Application> = Application.current;
		if (app != null && listener != null) app.onUpdate.remove(listener);
		listener = null;
	}

	static function currentBudget():Float
	{
		if (!adaptive) return budgetMs;
		var target:Float = lime.system.FrameStats.running ? 1000 / Math.max(1, lime.system.FrameStats.targetFps) : 16.6;
		var last:Float = lime.system.FrameStats.running ? lime.system.FrameStats.lastMs : 0;
		if (last <= 0) return budgetMs;
		var spare:Float = target - last + budgetMs * 0.5;
		return Math.max(minBudgetMs, Math.min(budgetMs * 2, spare));
	}

	static function update(_:Float):Void
	{
		frame++;
		if (paused) return;
		runOnce(currentBudget());
		if (tasks.length == 0)
		{
			detach();
			if (wasBusy)
			{
				wasBusy = false;
				onIdle.dispatch();
			}
		}
		else
			wasBusy = true;
	}

	static function runOnce(limitMs:Float):Int
	{
		var start:Float = Timer.stamp();
		var steps:Int = 0;
		var index:Int = 0;
		while (index < tasks.length)
		{
			var task = tasks[index];
			if (task.done)
			{
				tasks.splice(index, 1);
				continue;
			}
			if (task.readyFrame > frame)
			{
				index++;
				continue;
			}
			var finished:Bool = false;
			var stepStart:Float = Timer.stamp();
			try
			{
				finished = task.step();
			}
			catch (error:Dynamic)
			{
				task.cancel();
				tasks.splice(index, 1);
				task.onError.dispatch(error);
				continue;
			}
			task.steps++;
			task.spentMs += (Timer.stamp() - stepStart) * 1000;
			steps++;
			if (finished)
			{
				tasks.splice(index, 1);
				task.finish();
			}
			if ((Timer.stamp() - start) * 1000 >= limitMs) break;
		}
		lastSpentMs = (Timer.stamp() - start) * 1000;
		lastSteps = steps;
		return steps;
	}

	static function get_pending():Int
	{
		var count:Int = 0;
		for (task in tasks)
			if (!task.done) count++;
		return count;
	}
}
