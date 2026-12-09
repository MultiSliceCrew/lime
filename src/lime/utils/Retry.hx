package lime.utils;

import lime.app.Future;
import lime.app.Promise;

typedef RetryOptions =
{
	@:optional var attempts:Int;
	@:optional var delay:Float;
	@:optional var factor:Float;
	@:optional var maxDelay:Float;
	@:optional var jitter:Float;
	@:optional var shouldRetry:(error:Dynamic, attempt:Int) -> Bool;
	@:optional var onRetry:(error:Dynamic, attempt:Int, wait:Float) -> Void;
}

class Retry
{
	public static function delayFor(attempt:Int, ?options:RetryOptions):Float
	{
		var base = options != null && options.delay != null ? options.delay : 0.5;
		var factor = options != null && options.factor != null ? options.factor : 2;
		var maxDelay = options != null && options.maxDelay != null ? options.maxDelay : 30;
		var jitter = options != null && options.jitter != null ? options.jitter : 0.2;
		var wait = Math.min(maxDelay, base * Math.pow(factor, Math.max(0, attempt - 1)));
		if (jitter > 0) wait *= 1 + (Math.random() * 2 - 1) * jitter;
		return Math.max(0, wait);
	}

	public static function sync<T>(task:Int->T, ?options:RetryOptions):T
	{
		var attempts = options != null && options.attempts != null ? options.attempts : 3;
		var attempt = 1;
		while (true)
		{
			try
			{
				return task(attempt);
			}
			catch (e:Dynamic)
			{
				if (attempt >= attempts || !allowed(options, e, attempt)) throw e;
				var wait = delayFor(attempt, options);
				if (options != null && options.onRetry != null) options.onRetry(e, attempt, wait);
				#if sys
				Sys.sleep(wait);
				#end
				attempt++;
			}
		}
	}

	public static function future<T>(task:Int->Future<T>, ?options:RetryOptions):Future<T>
	{
		var promise = new Promise<T>();
		var attempts = options != null && options.attempts != null ? options.attempts : 3;
		function run(attempt:Int)
		{
			var started:Future<T> = null;
			try
			{
				started = task(attempt);
			}
			catch (e:Dynamic)
			{
				fail(promise, e, attempt, attempts, options, run);
				return;
			}
			if (started == null)
			{
				fail(promise, "Retry task returned no future", attempt, attempts, options, run);
				return;
			}
			started.onComplete(value -> if (!promise.isComplete && !promise.isError) promise.complete(value));
			started.onError(error -> fail(promise, error, attempt, attempts, options, run));
		}
		run(1);
		return promise.future;
	}

	static function fail<T>(promise:Promise<T>, error:Dynamic, attempt:Int, attempts:Int, options:RetryOptions, run:Int->Void):Void
	{
		if (promise.isComplete || promise.isError) return;
		if (attempt >= attempts || !allowed(options, error, attempt))
		{
			promise.error(error);
			return;
		}
		var wait = delayFor(attempt, options);
		if (options != null && options.onRetry != null) options.onRetry(error, attempt, wait);
		haxe.Timer.delay(() -> run(attempt + 1), Std.int(wait * 1000));
	}

	static function allowed(options:RetryOptions, error:Dynamic, attempt:Int):Bool
	{
		return options == null || options.shouldRetry == null || options.shouldRetry(error, attempt);
	}
}
