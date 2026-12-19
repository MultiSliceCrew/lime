package lime.utils;

import lime.app.Event;
import lime.app.Future;

enum abstract AssetLoadState(Int) from Int to Int
{
	var QUEUED = 0;
	var LOADING = 1;
	var DONE = 2;
	var FAILED = 3;
	var CANCELED = 4;
}

class AssetLoadRequest
{
	public var id(default, null):String;
	public var type(default, null):AssetType;
	public var priority(default, null):Int;
	public var group(default, null):String;
	public var state(default, null):AssetLoadState = QUEUED;
	public var value(default, null):Dynamic = null;
	public var error(default, null):Dynamic = null;
	public var bytesLoaded(default, null):Int = 0;
	public var bytesTotal(default, null):Int = 0;
	public var size(default, null):Float = 0;

	public var onComplete(default, null):Event<Dynamic->Void> = new Event<Dynamic->Void>();
	public var onError(default, null):Event<Dynamic->Void> = new Event<Dynamic->Void>();

	@:noCompletion private var __order:Int;

	@:noCompletion private function new(id:String, type:AssetType, priority:Int, group:String, order:Int)
	{
		this.id = id;
		this.type = type;
		this.priority = priority;
		this.group = group;
		__order = order;
	}

	public var finished(get, never):Bool;

	function get_finished():Bool
	{
		return state == DONE || state == FAILED || state == CANCELED;
	}
}

@:access(lime.utils.AssetLoadRequest)
class AssetLoader
{
	public var maxConcurrent:Int;
	public var memoryBudget:Float;
	public var useCache:Bool = true;
	public var paused(default, null):Bool = false;

	public var onProgress(default, null):Event<Int->Int->Void> = new Event<Int->Int->Void>();
	public var onLoaded(default, null):Event<AssetLoadRequest->Void> = new Event<AssetLoadRequest->Void>();
	public var onFailed(default, null):Event<AssetLoadRequest->Void> = new Event<AssetLoadRequest->Void>();
	public var onGroupComplete(default, null):Event<String->Void> = new Event<String->Void>();
	public var onComplete(default, null):Event<Void->Void> = new Event<Void->Void>();
	public var onBudgetExceeded(default, null):Event<Float->Void> = new Event<Float->Void>();

	public var queued(get, never):Int;
	public var loading(get, never):Int;
	public var total(default, null):Int = 0;
	public var finished(default, null):Int = 0;
	public var loadedBytes(default, null):Float = 0;
	public var progress(get, never):Float;

	var queue:Array<AssetLoadRequest> = [];
	var active:Array<AssetLoadRequest> = [];
	var requests:Map<String, AssetLoadRequest> = new Map();
	var groups:Map<String, Int> = new Map();
	var counter:Int = 0;

	public function new(maxConcurrent:Int = 4, memoryBudget:Float = 0)
	{
		this.maxConcurrent = maxConcurrent;
		this.memoryBudget = memoryBudget;
	}

	public function load(id:String, ?type:AssetType, priority:Int = 0, group:String = "default"):AssetLoadRequest
	{
		var resolved:AssetType = type != null ? type : guessType(id);
		var key:String = keyOf(id, resolved);
		var existing:Null<AssetLoadRequest> = requests.get(key);
		if (existing != null && existing.state != CANCELED && existing.state != FAILED)
		{
			if (existing.state == QUEUED && priority > existing.priority)
			{
				existing.priority = priority;
				sort();
			}
			return existing;
		}

		var request:AssetLoadRequest = new AssetLoadRequest(id, resolved, priority, group, counter++);
		requests.set(key, request);
		groups.set(group, (groups.exists(group) ? groups.get(group) : 0) + 1);
		queue.push(request);
		total++;
		sort();
		pump();
		return request;
	}

	public function loadAll(ids:Array<String>, priority:Int = 0, group:String = "default"):Array<AssetLoadRequest>
	{
		return [for (id in ids) load(id, null, priority, group)];
	}

	public function cancel(id:String, ?type:AssetType):Bool
	{
		var request:Null<AssetLoadRequest> = requests.get(keyOf(id, type != null ? type : guessType(id)));
		if (request == null || request.state != QUEUED) return false;
		queue.remove(request);
		request.state = CANCELED;
		finish(request);
		return true;
	}

	public function cancelGroup(group:String):Int
	{
		var count:Int = 0;
		for (request in queue.copy())
		{
			if (request.group != group) continue;
			queue.remove(request);
			request.state = CANCELED;
			finish(request);
			count++;
		}
		return count;
	}

	public function cancelAll():Void
	{
		for (request in queue.copy())
		{
			queue.remove(request);
			request.state = CANCELED;
			finish(request);
		}
	}

	public function pause():Void
	{
		paused = true;
	}

	public function resume():Void
	{
		paused = false;
		pump();
	}

	public function get(id:String, ?type:AssetType):Null<AssetLoadRequest>
	{
		return requests.get(keyOf(id, type != null ? type : guessType(id)));
	}

	public function groupProgress(group:String):Float
	{
		var count:Int = 0;
		var done:Int = 0;
		for (request in requests)
		{
			if (request.group != group) continue;
			count++;
			if (request.finished) done++;
		}
		return count == 0 ? 1 : done / count;
	}

	public function clear():Void
	{
		cancelAll();
		requests.clear();
		groups.clear();
		total = 0;
		finished = 0;
		loadedBytes = 0;
	}

	function pump():Void
	{
		while (!paused && active.length < maxConcurrent && queue.length > 0)
		{
			if (memoryBudget > 0 && loadedBytes >= memoryBudget)
			{
				onBudgetExceeded.dispatch(loadedBytes);
				paused = true;
				return;
			}
			start(queue.shift());
		}
	}

	function start(request:AssetLoadRequest):Void
	{
		request.state = LOADING;
		active.push(request);

		var future:Future<Dynamic> = null;
		try
		{
			future = switch (request.type)
			{
				case IMAGE: cast Assets.loadImage(request.id, useCache);
				case SOUND, MUSIC: cast Assets.loadAudioBuffer(request.id, useCache);
				case FONT: cast Assets.loadFont(request.id, useCache);
				case TEXT: cast Assets.loadText(request.id);
				default: cast Assets.loadBytes(request.id);
			}
		}
		catch (e:Dynamic)
		{
			fail(request, e);
			return;
		}

		future.onProgress(function(loaded:Int, total:Int):Void
		{
			request.bytesLoaded = loaded;
			request.bytesTotal = total;
		});
		future.onComplete(function(value:Dynamic):Void
		{
			if (request.state != LOADING) return;
			request.value = value;
			request.size = sizeOf(value);
			loadedBytes += request.size;
			request.state = DONE;
			active.remove(request);
			request.onComplete.dispatch(value);
			onLoaded.dispatch(request);
			finish(request);
			pump();
		});
		future.onError(function(error:Dynamic):Void
		{
			fail(request, error);
		});
	}

	function fail(request:AssetLoadRequest, error:Dynamic):Void
	{
		if (request.state != LOADING) return;
		request.error = error;
		request.state = FAILED;
		active.remove(request);
		request.onError.dispatch(error);
		onFailed.dispatch(request);
		finish(request);
		pump();
	}

	function finish(request:AssetLoadRequest):Void
	{
		finished++;
		onProgress.dispatch(finished, total);

		var left:Int = (groups.exists(request.group) ? groups.get(request.group) : 1) - 1;
		if (left <= 0)
		{
			groups.remove(request.group);
			onGroupComplete.dispatch(request.group);
		}
		else
		{
			groups.set(request.group, left);
		}

		if (finished >= total && queue.length == 0 && active.length == 0) onComplete.dispatch();
	}

	function sort():Void
	{
		queue.sort(function(a, b) return a.priority != b.priority ? b.priority - a.priority : a.__order - b.__order);
	}

	static function sizeOf(value:Dynamic):Float
	{
		if (value == null) return 0;
		if (Std.isOfType(value, lime.graphics.Image))
		{
			var image:lime.graphics.Image = cast value;
			return image.width * image.height * 4;
		}
		if (Std.isOfType(value, lime.media.AudioBuffer))
		{
			var buffer:lime.media.AudioBuffer = cast value;
			return buffer.data != null ? buffer.data.byteLength : 0;
		}
		if (Std.isOfType(value, haxe.io.Bytes)) return (cast value : haxe.io.Bytes).length;
		if (Std.isOfType(value, String)) return (cast value : String).length;
		return 0;
	}

	static function guessType(id:String):AssetType
	{
		var dot:Int = id.lastIndexOf(".");
		var extension:String = dot == -1 ? "" : id.substr(dot + 1).toLowerCase();
		return switch (extension)
		{
			case "png", "jpg", "jpeg", "gif", "bmp", "webp", "astc", "ktx", "ktx2": IMAGE;
			case "ogg", "wav", "mp3", "flac", "opus": SOUND;
			case "ttf", "otf": FONT;
			case "txt", "json", "xml", "csv", "hx", "hxs", "hxc", "lua", "frag", "vert", "ini", "yaml", "yml": TEXT;
			default: BINARY;
		}
	}

	static inline function keyOf(id:String, type:AssetType):String
	{
		return Std.string(type) + ":" + id;
	}

	function get_queued():Int
	{
		return queue.length;
	}

	function get_loading():Int
	{
		return active.length;
	}

	function get_progress():Float
	{
		return total == 0 ? 1 : finished / total;
	}
}
