package lime.net;

#if sys
import lime.app.Event;

class DownloadQueue
{
	public var concurrency(default, set):Int;
	public var retries:Int = 4;
	public var headers:Array<HTTPRequestHeader> = [];

	public var pending(default, null):Array<Downloader> = [];
	public var active(default, null):Array<Downloader> = [];
	public var completed(default, null):Array<Downloader> = [];
	public var failed(default, null):Array<Downloader> = [];
	public var paused(default, null):Bool = false;

	public var downloaded(get, never):Float;
	public var total(get, never):Float;
	public var progress(get, never):Float;
	public var bytesPerSecond(get, never):Float;
	public var remaining(get, never):Int;

	public var onItemComplete(default, null) = new Event<Downloader->Void>();
	public var onItemError(default, null) = new Event<Downloader->Dynamic->Void>();
	public var onProgress(default, null) = new Event<Float->Float->Void>();
	public var onComplete(default, null) = new Event<Void->Void>();

	public function new(concurrency:Int = 3)
	{
		this.concurrency = concurrency;
	}

	public function add(url:String, path:String, ?sha256:String, ?expectedSize:Int):Downloader
	{
		final downloader = new Downloader(url, path);
		downloader.retries = retries;
		downloader.headers = headers.copy();
		if (sha256 != null) downloader.expectedSha256 = sha256;
		if (expectedSize != null) downloader.expectedSize = expectedSize;
		pending.push(downloader);
		pump();
		return downloader;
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

	public function cancelAll(keepPartial:Bool = true):Void
	{
		for (downloader in active.copy())
			downloader.cancel(keepPartial);
		active = [];
		pending = [];
	}

	public function retryFailed():Void
	{
		final list = failed;
		failed = [];
		for (downloader in list)
			pending.push(downloader);
		pump();
	}

	function pump():Void
	{
		while (!paused && active.length < concurrency && pending.length > 0)
			start(pending.shift());
	}

	function start(downloader:Downloader):Void
	{
		active.push(downloader);
		downloader.onProgress.add((_, _) -> onProgress.dispatch(downloaded, total));
		downloader.start().onComplete(_ ->
		{
			active.remove(downloader);
			completed.push(downloader);
			onItemComplete.dispatch(downloader);
			finishOne();
		}).onError(error ->
		{
			if (!active.remove(downloader)) return;
			if (!downloader.cancelled) failed.push(downloader);
			onItemError.dispatch(downloader, error);
			finishOne();
		});
	}

	function finishOne():Void
	{
		onProgress.dispatch(downloaded, total);
		pump();
		if (active.length == 0 && pending.length == 0) onComplete.dispatch();
	}

	function all():Array<Downloader>
	{
		return completed.concat(active).concat(failed).concat(pending);
	}

	function get_downloaded():Float
	{
		var sum:Float = 0;
		for (downloader in all())
			sum += downloader.downloaded;
		return sum;
	}

	function get_total():Float
	{
		var sum:Float = 0;
		for (downloader in all())
		{
			if (downloader.total < 0) return -1;
			sum += downloader.total;
		}
		return sum;
	}

	function get_progress():Float
	{
		final count:Int = all().length;
		if (count == 0) return 1;
		final bytes:Float = total;
		if (bytes > 0) return Math.min(1, downloaded / bytes);
		return completed.length / count;
	}

	function get_bytesPerSecond():Float
	{
		var sum:Float = 0;
		for (downloader in active)
			sum += downloader.bytesPerSecond;
		return sum;
	}

	function get_remaining():Int
	{
		return active.length + pending.length;
	}

	function set_concurrency(value:Int):Int
	{
		concurrency = value < 1 ? 1 : value;
		pump();
		return concurrency;
	}
}
#end
