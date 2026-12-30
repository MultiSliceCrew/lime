package lime.net;

#if sys
import haxe.crypto.Sha256;
import haxe.io.Bytes;
import lime._internal.net.HTTPTransfer;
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
	public var timeout:Int = 30000;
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
		if (state != null)
		{
			state.cancelled = true;
			final transfer:Null<HTTPTransfer> = state.transfer;
			if (transfer != null) transfer.cancel();
		}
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
			cancelled: false,
			timeout: timeout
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
			pool = new ThreadPool(0, 6, MULTI_THREADED);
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
		if (state.cancelled) return;
		final offset:Float = state.offset;
		final transfer = new HTTPTransfer(state.url);
		state.transfer = transfer;
		transfer.maxRedirects = state.maxRedirects;
		transfer.timeout = state.timeout;
		transfer.headers.push(new HTTPRequestHeader("User-Agent", state.userAgent));
		transfer.headers.push(new HTTPRequestHeader("Accept-Encoding", "identity"));
		for (header in state.headers) transfer.headers.push(new HTTPRequestHeader(header.name, header.value));
		if (offset > 0) transfer.headers.push(new HTTPRequestHeader("Range", "bytes=" + Std.string(Math.ffloor(offset)) + "-"));

		final sink = new DownloadSink(state, output, offset);
		transfer.onHeaders = () ->
		{
			sink.status = transfer.status;
			sink.expected = readTotal(transfer, offset);
		};
		transfer.onData = sink.write;

		var error:Null<String> = null;
		try
		{
			transfer.run();
			sink.close();
		}
		catch (e:Dynamic)
		{
			error = Std.string(e);
			try sink.close() catch (_:Dynamic) {}
		}
		if (state.cancelled) return;

		final status:Int = transfer.status;
		if (status == 416 && offset > 0 && (sink.expected < 0 || sink.expected == offset))
		{
			output.sendComplete({owner: state.owner, loaded: offset});
			return;
		}
		if (error == null && (status < 200 || status >= 300)) error = "Http Error #" + status;
		if (error != null)
		{
			output.sendError({
				owner: state.owner,
				error: error,
				retryable: sink.failure == null && (status < 300 || status == 408 || status == 429 || status >= 500)
			});
			return;
		}
		output.sendComplete({owner: state.owner, loaded: sink.written});
	}

	static function readTotal(transfer:HTTPTransfer, offset:Float):Float
	{
		final range:Null<String> = transfer.header("Content-Range");
		if (range != null)
		{
			final value:Float = Std.parseFloat(range.substr(range.lastIndexOf("/") + 1));
			if (!Math.isNaN(value)) return value;
		}
		final length:Null<String> = transfer.header("Content-Length");
		if (length != null && transfer.status < 300)
		{
			final value:Float = Std.parseFloat(length);
			if (!Math.isNaN(value)) return transfer.status == 206 ? value + offset : value;
		}
		return -1;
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
	var timeout:Int;
	@:optional var transfer:HTTPTransfer;
}

private class DownloadSink
{
	public var status:Int = 0;
	public var expected:Float = -1;
	public var written(default, null):Float;
	public var failure(default, null):Null<String> = null;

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

	public function write(buffer:Bytes, position:Int, length:Int):Void
	{
		if (state.cancelled) throw "Cancelled";
		if (status >= 300) return;
		try
		{
			if (file == null) open();
			final target:FileOutput = cast file;
			target.writeFullBytes(buffer, position, length);
		}
		catch (e:Dynamic)
		{
			failure = "Could not write " + state.partPath + ": " + Std.string(e);
			throw failure;
		}
		written += length;
		final now:Float = haxe.Timer.stamp();
		if (now - lastReport < state.progressInterval) return;
		lastReport = now;
		work.sendProgress({owner: state.owner, loaded: written, total: expected});
	}

	public function close():Void
	{
		if (file == null && status == 200) open();
		if (file == null) return;
		final target:FileOutput = cast file;
		file = null;
		target.flush();
		target.close();
	}

	function open():Void
	{
		if (status == 206 && state.offset > 0)
		{
			file = File.append(state.partPath, true);
			return;
		}
		written = 0;
		file = File.write(state.partPath, true);
	}
}
#end
