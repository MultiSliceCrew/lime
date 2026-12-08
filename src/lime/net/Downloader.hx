package lime.net;

#if sys
import haxe.crypto.Sha256;
import haxe.io.Bytes;
import haxe.io.Output;
import lime.app.Event;
import lime.app.Future;
import lime.app.Promise;
import lime.system.ThreadPool;
import lime.system.WorkOutput;
import sys.FileSystem;
import sys.io.File;
import sys.io.FileOutput;

class Downloader
{
	static var pool:ThreadPool;

	public var url(default, null):String;
	public var path(default, null):String;
	public var partPath(get, never):String;
	public var headers:Array<HTTPRequestHeader> = [];
	public var userAgent:String = "lime-downloader";
	public var retries:Int = 4;
	public var retryDelay:Float = 1;
	public var maxRedirects:Int = 8;
	public var expectedSha256:Null<String> = null;
	public var expectedSize:Int = -1;
	public var progressInterval:Float = 0.1;

	public var downloaded(default, null):Float = 0;
	public var total(default, null):Float = -1;
	public var running(default, null):Bool = false;
	public var cancelled(default, null):Bool = false;
	public var attempts(default, null):Int = 0;
	public var bytesPerSecond(default, null):Float = 0;
	public var progress(get, never):Float;

	public var onProgress(default, null) = new Event<Float->Float->Void>();
	public var onComplete(default, null) = new Event<String->Void>();
	public var onError(default, null) = new Event<Dynamic->Void>();

	var promise:Promise<String>;
	var state:DownloadState;
	var startTime:Float = 0;
	var startBytes:Float = 0;

	public function new(url:String, path:String)
	{
		this.url = url;
		this.path = path;
	}

	public static function download(url:String, path:String, ?onProgress:Float->Float->Void):Future<String>
	{
		final downloader = new Downloader(url, path);
		if (onProgress != null) downloader.onProgress.add(onProgress);
		return downloader.start();
	}

	public function start():Future<String>
	{
		if (running && promise != null) return promise.future;
		promise = new Promise<String>();
		running = true;
		cancelled = false;
		attempts = 0;
		run();
		return promise.future;
	}

	public function cancel(keepPartial:Bool = true):Void
	{
		if (!running) return;
		cancelled = true;
		running = false;
		if (state != null) state.cancelled = true;
		if (!keepPartial) deletePartial();
		if (promise != null && !promise.isComplete && !promise.isError) promise.error("Cancelled");
	}

	public function deletePartial():Void
	{
		try
		{
			if (FileSystem.exists(partPath)) FileSystem.deleteFile(partPath);
		}
		catch (_:Dynamic) {}
	}

	function run():Void
	{
		attempts++;
		var offset:Float = 0;
		try
		{
			if (FileSystem.exists(partPath)) offset = FileSystem.stat(partPath).size;
			final directory:String = haxe.io.Path.directory(path);
			if (directory.length > 0 && !FileSystem.exists(directory)) FileSystem.createDirectory(directory);
		}
		catch (_:Dynamic) {}
		downloaded = offset;
		startBytes = offset;
		startTime = haxe.Timer.stamp();
		state = {
			owner: this,
			url: url,
			partPath: partPath,
			offset: offset,
			headers: [for (header in headers) {name: header.name, value: header.value}],
			userAgent: userAgent,
			maxRedirects: maxRedirects,
			progressInterval: progressInterval,
			cancelled: false
		};
		getPool().run(work, state);
	}

	function handleProgress(loaded:Float, expected:Float):Void
	{
		if (!running) return;
		downloaded = loaded;
		if (expected > 0) total = expected;
		final elapsed:Float = haxe.Timer.stamp() - startTime;
		if (elapsed > 0) bytesPerSecond = (loaded - startBytes) / elapsed;
		onProgress.dispatch(downloaded, total);
	}

	function handleComplete(loaded:Float):Void
	{
		if (!running) return;
		downloaded = loaded;
		if (total < 0) total = loaded;
		try
		{
			if (expectedSize >= 0 && loaded != expectedSize) throw 'Expected $expectedSize bytes, got $loaded';
			if (expectedSha256 != null)
			{
				final hash:String = Sha256.make(File.getBytes(partPath)).toHex();
				if (hash.toLowerCase() != expectedSha256.toLowerCase())
				{
					deletePartial();
					throw 'Checksum mismatch, expected $expectedSha256 but got $hash';
				}
			}
			if (FileSystem.exists(path)) FileSystem.deleteFile(path);
			FileSystem.rename(partPath, path);
		}
		catch (e:Dynamic)
		{
			fail(e, false);
			return;
		}
		running = false;
		onProgress.dispatch(downloaded, total);
		onComplete.dispatch(path);
		promise.complete(path);
	}

	function handleError(error:Dynamic, retryable:Bool):Void
	{
		if (!running) return;
		if (retryable && attempts <= retries)
		{
			final wait:Float = retryDelay * Math.pow(2, attempts - 1);
			haxe.Timer.delay(() -> if (running) run(), Std.int(wait * 1000));
			return;
		}
		fail(error, true);
	}

	function fail(error:Dynamic, keepPartial:Bool):Void
	{
		running = false;
		if (!keepPartial) deletePartial();
		onError.dispatch(error);
		if (!promise.isComplete && !promise.isError) promise.error(error);
	}

	inline function get_partPath():String
	{
		return path + ".part";
	}

	function get_progress():Float
	{
		return total > 0 ? Math.min(1, downloaded / total) : 0;
	}

	static function getPool():ThreadPool
	{
		if (pool == null)
		{
			pool = new ThreadPool(0, 2, MULTI_THREADED);
			pool.onProgress.add(message -> message.owner.handleProgress(message.loaded, message.total));
			pool.onComplete.add(message -> message.owner.handleComplete(message.loaded));
			pool.onError.add(message ->
			{
				if (message != null && Reflect.hasField(message, "owner")) message.owner.handleError(message.error, message.retryable);
			});
		}
		return pool;
	}

	static function work(state:DownloadState, output:WorkOutput):Void
	{
		var url:String = state.url;
		var offset:Float = state.offset;
		var redirects:Int = 0;
		while (true)
		{
			if (state.cancelled) return;
			final http = new sys.Http(url);
			http.setHeader("User-Agent", state.userAgent);
			http.setHeader("Accept-Encoding", "identity");
			for (header in state.headers) http.setHeader(header.name, header.value);
			if (offset > 0) http.setHeader("Range", 'bytes=${Std.int(offset)}-');

			var status:Int = 0;
			final sink = new DownloadSink(state, output, offset);
			http.onStatus = code ->
			{
				status = code;
				sink.status = code;
				sink.expected = readTotal(http.responseHeaders, code, offset);
			};
			try
			{
				http.customRequest(false, sink);
				sink.close();
			}
			catch (e:Dynamic)
			{
				sink.close();
				if (state.cancelled) return;
				if (status == 416 && offset > 0)
				{
					output.sendComplete({owner: state.owner, loaded: offset});
					return;
				}
				final location:Null<String> = header(http.responseHeaders, "Location");
				if (status >= 300 && status < 400 && location != null && redirects < state.maxRedirects)
				{
					redirects++;
					url = resolve(url, location);
					continue;
				}
				final retryable:Bool = status == 0 || status == 408 || status == 429 || status >= 500;
				output.sendError({owner: state.owner, error: Std.string(e), retryable: retryable});
				return;
			}
			if (state.cancelled) return;
			final location:Null<String> = header(http.responseHeaders, "Location");
			if (status >= 300 && status < 400 && location != null && redirects < state.maxRedirects)
			{
				redirects++;
				url = resolve(url, location);
				continue;
			}
			output.sendComplete({owner: state.owner, loaded: sink.written});
			return;
		}
	}

	static function readTotal(headers:Map<String, String>, status:Int, offset:Float):Float
	{
		final range:Null<String> = header(headers, "Content-Range");
		if (range != null)
		{
			final slash:Int = range.lastIndexOf("/");
			if (slash >= 0)
			{
				final value:Null<Float> = Std.parseFloat(range.substr(slash + 1));
				if (value != null && !Math.isNaN(value)) return value;
			}
		}
		final length:Null<String> = header(headers, "Content-Length");
		if (length != null)
		{
			final value:Float = Std.parseFloat(length);
			if (!Math.isNaN(value)) return status == 206 ? value + offset : value;
		}
		return -1;
	}

	static function header(headers:Map<String, String>, name:String):Null<String>
	{
		if (headers == null) return null;
		final lower:String = name.toLowerCase();
		for (key in headers.keys())
		{
			if (key.toLowerCase() == lower) return headers.get(key);
		}
		return null;
	}

	static function resolve(base:String, location:String):String
	{
		if (location.indexOf("://") > 0) return location;
		final schemeEnd:Int = base.indexOf("://");
		final hostEnd:Int = base.indexOf("/", schemeEnd + 3);
		final root:String = hostEnd < 0 ? base : base.substr(0, hostEnd);
		if (StringTools.startsWith(location, "/")) return root + location;
		final lastSlash:Int = base.lastIndexOf("/");
		return (lastSlash > schemeEnd + 2 ? base.substr(0, lastSlash + 1) : root + "/") + location;
	}
}

private typedef DownloadState =
{
	var owner:Downloader;
	var url:String;
	var partPath:String;
	var offset:Float;
	var headers:Array<{name:String, value:String}>;
	var userAgent:String;
	var maxRedirects:Int;
	var progressInterval:Float;
	var cancelled:Bool;
}

private class DownloadSink extends Output
{
	public var status:Int = 0;
	public var expected:Float = -1;
	public var written(default, null):Float;

	var state:DownloadState;
	var work:WorkOutput;
	var file:Null<FileOutput> = null;
	var lastReport:Float = 0;

	public function new(state:DownloadState, work:WorkOutput, offset:Float)
	{
		this.state = state;
		this.work = work;
		this.written = offset;
	}

	override public function writeByte(c:Int):Void
	{
		final single = Bytes.alloc(1);
		single.set(0, c);
		writeBytes(single, 0, 1);
	}

	override public function writeBytes(buffer:Bytes, position:Int, length:Int):Int
	{
		if (state.cancelled) throw "Cancelled";
		if (status >= 300) return length;
		if (file == null) open();
		final target:FileOutput = cast file;
		target.writeBytes(buffer, position, length);
		written += length;
		final now:Float = haxe.Timer.stamp();
		if (now - lastReport >= state.progressInterval)
		{
			lastReport = now;
			work.sendProgress({owner: state.owner, loaded: written, total: expected});
		}
		return length;
	}

	override public function close():Void
	{
		if (file != null)
		{
			file.flush();
			file.close();
			file = null;
		}
	}

	function open():Void
	{
		if (status == 206 && state.offset > 0)
		{
			file = File.append(state.partPath, true);
		}
		else
		{
			written = 0;
			file = File.write(state.partPath, true);
		}
	}
}
#end
