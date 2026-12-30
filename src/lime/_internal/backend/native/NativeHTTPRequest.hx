package lime._internal.backend.native;

import haxe.io.Bytes;
import haxe.io.BytesOutput;

import lime._internal.format.GZip;
import lime._internal.net.HTTPTransfer;
import lime.app.Future;
import lime.app.Promise;
import lime.net.HTTPRequest;
import lime.net.HTTPRequestHeader;
import lime.system.ThreadPool;
import lime.system.WorkOutput;

class NativeHTTPRequest
{
	private static inline var MAX_REQUESTS:Int = 6;
	private static inline var MAX_PREPARED:Float = 1073741824;
	private static inline var PROGRESS_SECONDS:Float = 1 / 60;

	private static var localThreadPool:ThreadPool;
	private static var httpThreadPool:ThreadPool;

	private var job:Null<HTTPJob>;
	private var parent:_IHTTPRequest;

	public function new() {}

	public function cancel():Void
	{
		final current:Null<HTTPJob> = job;
		job = null;
		if (current == null) return;
		current.canceled = true;
		#if sys
		if (current.transfer != null) current.transfer.cancel();
		#end
	}

	public function init(parent:_IHTTPRequest):Void
	{
		this.parent = parent;
	}

	public function loadData(uri:String, binary:Bool = true):Future<Bytes>
	{
		if (uri == null)
		{
			return cast Future.withError(new _HTTPRequestErrorResponse("The URI must not be null", null));
		}

		cancel();
		final current:HTTPJob = {
			owner: this,
			promise: new Promise<Bytes>(),
			uri: uri,
			canceled: false
		};
		job = current;

		if (!~/^https?:\/\//i.match(uri))
		{
			if (localThreadPool == null) localThreadPool = createPool(1);
			localThreadPool.run(loadFile, current);
			return current.promise.future;
		}

		#if sys
		current.transfer = createTransfer(uri);
		if (httpThreadPool == null) httpThreadPool = createPool(MAX_REQUESTS);
		httpThreadPool.run(loadAddress, current);
		return current.promise.future;
		#else
		return cast Future.withError(new _HTTPRequestErrorResponse("This platform cannot load " + uri, null));
		#end
	}

	public function loadText(uri:String):Future<String>
	{
		final promise = new Promise<String>();
		final future:Future<Bytes> = loadData(uri, false);
		future.onProgress(promise.progress);
		future.onError(promise.error);
		future.onComplete(bytes -> promise.complete(bytes == null ? null : bytes.getString(0, bytes.length)));
		return promise.future;
	}

	private static function createPool(threads:Int):ThreadPool
	{
		final pool = new ThreadPool(0, threads, MULTI_THREADED);
		pool.onProgress.add(handleProgress);
		pool.onComplete.add(handleComplete);
		pool.onError.add(handleError);
		return pool;
	}

	private static function loadFile(state:Dynamic, output:WorkOutput):Void
	{
		final job:HTTPJob = state;
		final bytes:Null<Bytes> = lime.utils.Bytes.fromFile(job.uri);
		if (bytes == null)
		{
			output.sendError({job: job, status: 0, error: "Cannot load file: " + job.uri, result: null});
			return;
		}
		output.sendProgress({job: job, loaded: bytes.length, total: bytes.length});
		output.sendComplete({job: job, status: 0, result: bytes});
	}

	#if sys
	private function createTransfer(uri:String):HTTPTransfer
	{
		final transfer = new HTTPTransfer(uri);
		transfer.method = Std.string(parent.method).toUpperCase();
		transfer.timeout = parent.timeout;
		transfer.followRedirects = parent.followRedirects;
		transfer.verifyCertificates = parent.verifyCertificates;
		transfer.manageCookies = parent.manageCookies;

		var contentType:Null<String> = null;
		final names:Map<String, Bool> = [];
		if (parent.headers != null)
		{
			for (header in parent.headers)
			{
				final name:String = Std.string(header.name);
				names.set(name.toLowerCase(), true);
				if (name.toLowerCase() == "content-type") contentType = header.value;
				else
					transfer.headers.push(new HTTPRequestHeader(name, header.value));
			}
		}

		if (parent.contentType != null && (contentType == null || parent.contentType != "application/x-www-form-urlencoded"))
			contentType = parent.contentType;
		if (contentType != null) transfer.headers.push(new HTTPRequestHeader("Content-Type", contentType));
		if (parent.userAgent != null) transfer.headers.push(new HTTPRequestHeader("User-Agent", parent.userAgent));
		else if (!names.exists("user-agent")) transfer.headers.push(new HTTPRequestHeader("User-Agent", "lime"));
		if (!names.exists("accept-encoding") && !names.exists("range")) transfer.headers.push(new HTTPRequestHeader("Accept-Encoding", "gzip"));

		if (parent.data != null)
		{
			transfer.body = parent.data;
			return transfer;
		}

		final form:String = encodeForm(parent.formData);
		if (form.length == 0) return transfer;
		if (transfer.method == "GET" || transfer.method == "HEAD")
		{
			final hash:Int = uri.indexOf("#");
			final plain:String = hash < 0 ? uri : uri.substr(0, hash);
			transfer.url = plain + (plain.indexOf("?") < 0 ? "?" : "&") + form;
		}
		else
			transfer.body = Bytes.ofString(form);
		return transfer;
	}

	private static function encodeForm(form:Null<Map<String, Dynamic>>):String
	{
		if (form == null) return "";
		final parts:Array<String> = [];
		for (key => value in form)
		{
			final name:String = StringTools.urlEncode(key) + "=";
			if (key.indexOf("[]") >= 0 && (value is Array))
			{
				for (item in (value : Array<Dynamic>)) parts.push(name + StringTools.urlEncode(Std.string(item)));
			}
			else
				parts.push(name + StringTools.urlEncode(Std.string(value)));
		}
		return parts.join("&");
	}

	private static function loadAddress(state:Dynamic, output:WorkOutput):Void
	{
		final job:HTTPJob = state;
		final transfer:HTTPTransfer = job.transfer;
		if (job.canceled) return;

		var exact:Null<Bytes> = null;
		var loose:Null<BytesOutput> = null;
		var loaded:Int = 0;
		var reported:Float = 0;

		transfer.onData = (bytes, position, length) ->
		{
			if (exact == null && loose == null)
			{
				if (transfer.expected > 0 && transfer.expected < MAX_PREPARED) exact = Bytes.alloc(Std.int(transfer.expected));
				else
					loose = new BytesOutput();
			}
			if (exact != null) exact.blit(loaded, bytes, position, length);
			else
				loose.writeFullBytes(bytes, position, length);
			loaded += length;

			final now:Float = Sys.time();
			if (now - reported < PROGRESS_SECONDS) return;
			reported = now;
			output.sendProgress({job: job, loaded: loaded, total: transfer.expected > 0 ? Std.int(transfer.expected) : 0});
		};

		try
		{
			transfer.run();
		}
		catch (e:Dynamic)
		{
			if (!job.canceled) output.sendError({job: job, status: transfer.status, error: Std.string(e), result: null});
			return;
		}
		if (job.canceled) return;

		var result:Bytes = exact != null ? exact : (loose != null ? loose.getBytes() : Bytes.alloc(0));
		final encoding:Null<String> = transfer.header("Content-Encoding");
		if (encoding != null && encoding.toLowerCase().indexOf("gzip") >= 0 && result.length > 0)
		{
			final plain:Null<Bytes> = GZip.decompress(result);
			if (plain == null)
			{
				output.sendError({job: job, status: transfer.status, error: "The server sent damaged compressed data", result: null});
				return;
			}
			result = plain;
		}

		output.sendProgress({job: job, loaded: result.length, total: result.length});
		if (transfer.status >= 400) output.sendError({job: job, status: transfer.status, error: "Status " + transfer.status, result: result});
		else
			output.sendComplete({job: job, status: transfer.status, result: result});
	}
	#end

	private static function handleProgress(state:Dynamic):Void
	{
		final job:HTTPJob = state.job;
		if (job.canceled || job.promise.isComplete || job.promise.isError) return;
		job.promise.progress(state.loaded, state.total);
	}

	private static function handleComplete(state:Dynamic):Void
	{
		final job:HTTPJob = state.job;
		if (!settle(job, state.status)) return;
		job.promise.complete(state.result);
	}

	private static function handleError(state:Dynamic):Void
	{
		if (state == null || !Reflect.hasField(state, "job")) return;
		final job:HTTPJob = state.job;
		if (!settle(job, state.status)) return;
		job.promise.error(new _HTTPRequestErrorResponse(state.error, state.result));
	}

	private static function settle(job:HTTPJob, status:Int):Bool
	{
		if (job.canceled || job.promise.isComplete || job.promise.isError) return false;
		final owner:NativeHTTPRequest = job.owner;
		if (owner.job == job) owner.job = null;
		#if sys
		if (job.transfer == null) return true;
		owner.parent.responseStatus = status;
		if (owner.parent.enableResponseHeaders) owner.parent.responseHeaders = job.transfer.responseHeaders;
		#end
		return true;
	}
}

private typedef HTTPJob =
{
	var owner:NativeHTTPRequest;
	var promise:Promise<Bytes>;
	var uri:String;
	var canceled:Bool;
	#if sys
	@:optional var transfer:HTTPTransfer;
	#end
}
