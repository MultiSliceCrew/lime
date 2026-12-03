package lime.media;

import haxe.Int64;
import haxe.io.Bytes;

import lime.app.Future;
import lime.utils.ArrayBufferView;
import lime.utils.Log;
#if lime_howlerjs
import lime.media.howlerjs.Howl;

#if (js && html5)
import js.html.Blob;
import js.html.URL;
#end
#elseif lime_miniaudio
import lime.media.miniaudio.MAAudioBuffer;
import lime.media.miniaudio.MAAudioRingBuffer;
import lime.media.miniaudio.MADataFormat;
import lime.media.miniaudio.MADecoder;
import lime.media.miniaudio.MADecoderConfig;
import lime.media.miniaudio.MAFormat;
import lime.system.ThreadPool;
import lime.system.WorkOutput;

#if cpp
import cpp.Pointer;

import lime.media.miniaudio.MAHelpers;
import lime.utils.Float32Array;
import lime.utils.Int16Array;
import lime.utils.Int32Array;
import lime.utils.UInt8Array;
#end
#end

/**
	The `AudioBuffer` class represents a buffer of audio data that can be played back using an `AudioSource`.
	It supports a variety of audio formats and platforms, providing a consistent API for loading and managing audio data.

	Depending on the platform, the audio backend may differ, but the class provides a unified interface for accessing
	audio data, whether it's stored in memory, loaded from a file, or streamed.

	@see lime.media.AudioSource
**/
@:access(lime.utils.Assets)
class AudioBuffer
{
	/**
		The number of bits per sample in the audio data.
	**/
	#if lime_miniaudio
	public var bitsPerSample(get, never):Int;
	#else
	public var bitsPerSample:Int;
	#end

	/**
		The number of audio channels (e.g., 1 for mono, 2 for stereo).
	**/
	public var channels:Int;

	/**
		The sample rate of the audio data, in Hz.
	**/
	public var sampleRate:Int;

	#if lime_miniaudio
	/**
		The format of the audio data.
	**/
	public var format:MAFormat;
	#end

	/**
		The number of audio frames.
	**/
	public var frames:Int64;

	/**
		The raw audio data stored as a `ArrayBufferView`.
	**/
	public var data:ArrayBufferView;

	#if lime_howlerjs
	@:noCompletion private var __srcHowl:Howl;
	@:noCompletion private var __srcHowlerDefaultSprite:String;
	#if (js && html5)
	@:noCompletion private var __srcObjectURL:String;
	#end
	#elseif lime_miniaudio
	@:noCompletion private static var __localThreadPool:ThreadPool;

	@:noCompletion private var __audioSources:Array<AudioSource>;

	@:noCompletion private var __srcMADecoder:MADecoder;
	@:noCompletion private var __srcMAAudioBuffer:MAAudioBuffer;
	@:noCompletion private var __srcMAAudioRingBuffer:MAAudioRingBuffer;
	@:noCompletion private var __srcBytes:Bytes;
	#end
	@:noCompletion private var __srcCustom:Dynamic;

	public static var urlCacheEnabled:Bool = true;
	public static var urlCacheLimit:Int = 64 * 1024 * 1024;
	public static var urlTimeout:Int = 30000;
	public static var urlHeaders:Array<lime.net.HTTPRequestHeader> = [];

	@:noCompletion private static var __urlCache:Map<String, Bytes> = [];
	@:noCompletion private static var __urlCacheOrder:Array<String> = [];
	@:noCompletion private static var __urlCacheSize:Int = 0;
	@:noCompletion private static var __urlPending:Map<String, Array<Bytes->Void>> = [];

	public var sourceURL(default, null):Null<String> = null;

	/**
		Creates a new, empty `AudioBuffer` instance.
	**/
	public function new()
	{
		#if lime_miniaudio
		__audioSources = [];
		#end
	}

	/**
		Returns whether this `AudioBuffer` is valid or not.
	**/
	public function isValid():Bool
	{
		#if (js && html5 && lime_howlerjs)
		return __srcHowl != null;
		#elseif (lime_cffi && lime_miniaudio && !macro)
		final validMADataSource:Bool = __srcMADecoder != null || __srcMAAudioBuffer != null || __srcMAAudioRingBuffer != null;

		final validData:Bool = data != null && data.length > 0;

		return validMADataSource || validData;
		#else
		return __srcCustom != null;
		#end
	}

	/**
		Disposes of the resources used by this `AudioBuffer`, such as unloading any associated audio data.
	**/
	public function dispose():Void
	{
		#if (js && html5 && lime_howlerjs)
		if (__srcHowl != null)
		{
			__srcHowl.unload();
		}
		#elseif (lime_cffi && lime_miniaudio && !macro)
		for (source in __audioSources.copy())
		{
			source.dispose();
		}

		if (__srcMADecoder != null)
		{
			__srcMADecoder.uninit();
			__srcMADecoder = null;
		}
		else if (__srcMAAudioBuffer != null)
		{
			__srcMAAudioBuffer.uninit();
			__srcMAAudioBuffer = null;
		}
		else if (__srcMAAudioRingBuffer != null)
		{
			__srcMAAudioRingBuffer.uninit();
			__srcMAAudioRingBuffer = null;
		}
		else if (data != null && data.length > 0)
		{
			data.buffer = null;
			data = null;
		}
		__srcBytes = null;
		#end
	}

	/**
		Creates an `AudioBuffer` from a `Bytes` object.

		@param bytes The `Bytes` object containing the audio data.
		@param stream Whether to use memory streaming instead of directly decoding all the audio data.
		@return An `AudioBuffer` instance with the decoded audio data.
	**/
	public static function fromBytes(bytes:Bytes, ?stream:Bool = false):AudioBuffer
	{
		if (bytes == null)
		{
			return null;
		}

		#if (js && html5 && lime_howlerjs)
		return __createFromBytes(bytes, true);
		#elseif (lime_cffi && lime_miniaudio && !macro)
		final config:MADecoderConfig = new MADecoderConfig();

		config.format = stream ? F32 : S16;

		final buffer:AudioBuffer = __createFromMADecoder(MADecoder.init_memory(bytes, config), stream);
		if (buffer != null && stream)
			buffer.__srcBytes = bytes;
		return buffer;
		#else
		return null;
		#end
	}

	/**
		Creates an `AudioBuffer` from a file.

		@param path The file path to the audio data.
		@param stream Whether to use file streaming instead of directly decoding all the audio data.
		@return An `AudioBuffer` instance with the audio data loaded from the file.
	**/
	public static function fromFile(path:String, ?stream:Bool = false):AudioBuffer
	{
		if (path == null)
		{
			return null;
		}

		#if (js && html5 && lime_howlerjs)
		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcHowl = new Howl({src: [path], preload: false});
		if (isURL(path))
			audioBuffer.sourceURL = path;
		return audioBuffer;
		#elseif (lime_cffi && lime_miniaudio && !macro)
		if (isURL(path))
			return fromURL(path, stream);

		final config:MADecoderConfig = new MADecoderConfig();

		config.format = stream ? F32 : S16;

		return __createFromMADecoder(MADecoder.init_file(path, config), stream);
		#else
		return null;
		#end
	}

	/**
		Asynchronously loads an `AudioBuffer` from a `Bytes` object.

		@param bytes The `Bytes` object containing the audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromBytes(bytes:Bytes):Future<AudioBuffer>
	{
		if (bytes == null)
		{
			return Future.withValue(null);
		}

		#if (js && html5 && lime_howlerjs)
		var promise = new lime.app.Promise<AudioBuffer>();

		var audioBuffer = __createFromBytes(bytes, false);

		if (audioBuffer != null && audioBuffer.__srcHowl != null)
		{
			audioBuffer.__srcHowl.on("load", function()
			{
				promise.complete(audioBuffer);
			});

			audioBuffer.__srcHowl.on("loaderror", function(id, msg)
			{
				audioBuffer.dispose();
				promise.error(msg);
			});

			audioBuffer.__srcHowl.load();
		}
		else
		{
			promise.error("Unsupported audio format");
		}

		return promise.future;
		#elseif (lime_cffi && lime_miniaudio && !macro)
		if (__localThreadPool == null)
		{
			__localThreadPool = new ThreadPool(0, 1);
			__localThreadPool.onComplete.add(localThreadPool_onComplete);
			__localThreadPool.onError.add(localThreadPool_onError);
		}

		var promise = new lime.app.Promise<AudioBuffer>();

		__localThreadPool.run(localThreadPool_doWork, {promise: promise, bytes: bytes});

		return promise.future;
		#else
		return Future.withValue(null);
		#end
	}

	/**
		Asynchronously loads an `AudioBuffer` from a file.

		@param path The file path to the audio data.
		@return A `Future` that resolves to the loaded `AudioBuffer`.
	**/
	public static function loadFromFile(path:String):Future<AudioBuffer>
	{
		if (path == null)
		{
			return Future.withValue(null);
		}

		#if !(js && html5)
		if (isURL(path))
		{
			return loadFromURL(path);
		}
		#end

		#if (js && html5 && lime_howlerjs)
		var promise = new lime.app.Promise<AudioBuffer>();

		var audioBuffer = AudioBuffer.fromFile(path);

		if (audioBuffer != null)
		{
			audioBuffer.__srcHowl.on("load", function()
			{
				promise.complete(audioBuffer);
			});

			audioBuffer.__srcHowl.on("loaderror", function(id, msg)
			{
				audioBuffer.dispose();
				promise.error(msg);
			});

			audioBuffer.__srcHowl.load();
		}
		else
		{
			promise.error(null);
		}

		return promise.future;
		#elseif (lime_cffi && lime_miniaudio && !macro)
		if (__localThreadPool == null)
		{
			__localThreadPool = new ThreadPool(0, 1);
			__localThreadPool.onComplete.add(localThreadPool_onComplete);
			__localThreadPool.onError.add(localThreadPool_onError);
		}

		var promise = new lime.app.Promise<AudioBuffer>();

		__localThreadPool.run(localThreadPool_doWork, {promise: promise, path: path});

		return promise.future;
		#else
		return Future.withValue(null);
		#end
	}

	public static function isURL(path:Null<String>):Bool
	{
		if (path == null)
			return false;
		final lower:String = path.substr(0, 8).toLowerCase();
		return StringTools.startsWith(lower, 'http://') || StringTools.startsWith(lower, 'https://');
	}

	public static function loadFromURL(url:String, stream:Bool = false):Future<AudioBuffer>
	{
		if (url == null || url.length == 0)
		{
			return Future.withValue(null);
		}

		#if (js && html5 && lime_howlerjs)
		return loadFromFile(url).then(function(buffer:AudioBuffer)
		{
			if (buffer != null)
				buffer.sourceURL = url;
			return Future.withValue(buffer);
		});
		#elseif (lime_cffi && lime_miniaudio && !macro)
		var promise = new lime.app.Promise<AudioBuffer>();

		loadURLBytes(url).onComplete(function(bytes:Bytes)
		{
			if (bytes == null || bytes.length == 0)
			{
				promise.error('Cannot load URL: ' + url);
				return;
			}

			if (stream)
			{
				final buffer:AudioBuffer = fromBytes(bytes, true);
				if (buffer == null)
				{
					promise.error('Unsupported audio format: ' + url);
					return;
				}
				buffer.sourceURL = url;
				promise.complete(buffer);
				return;
			}

			loadFromBytes(bytes).onComplete(function(buffer:AudioBuffer)
			{
				if (buffer == null)
				{
					promise.error('Unsupported audio format: ' + url);
					return;
				}
				buffer.sourceURL = url;
				promise.complete(buffer);
			}).onError(function(error:Dynamic)
			{
				promise.error(error);
			});
		}).onError(function(error:Dynamic)
		{
			promise.error(error);
		});

		return promise.future;
		#else
		return Future.withValue(null);
		#end
	}

	public static function fromURL(url:String, stream:Bool = false):AudioBuffer
	{
		if (url == null || url.length == 0)
		{
			return null;
		}

		#if (js && html5 && lime_howlerjs)
		return fromFile(url, stream);
		#elseif (lime_cffi && lime_miniaudio && !macro && sys)
		var bytes:Bytes = __urlCache.get(url);
		if (bytes == null)
		{
			bytes = __downloadSync(url);
			if (bytes == null)
				return null;
			__cacheURL(url, bytes);
		}
		final buffer:AudioBuffer = fromBytes(bytes, stream);
		if (buffer != null)
			buffer.sourceURL = url;
		return buffer;
		#else
		return null;
		#end
	}

	public static function loadURLBytes(url:String):Future<Bytes>
	{
		var promise = new lime.app.Promise<Bytes>();

		final cached:Bytes = __urlCache.get(url);
		if (cached != null)
		{
			__touchURL(url);
			promise.complete(cached);
			return promise.future;
		}

		final waiting:Array<Bytes->Void> = __urlPending.get(url);
		if (waiting != null)
		{
			waiting.push(function(bytes:Bytes)
			{
				if (bytes != null)
					promise.complete(bytes);
				else
					promise.error('Cannot load URL: ' + url);
			});
			return promise.future;
		}

		__urlPending.set(url, []);

		var request = new lime.net.HTTPRequest<Bytes>(url);
		request.timeout = urlTimeout;
		request.followRedirects = true;
		for (header in urlHeaders)
			request.headers.push(header);

		request.load().onComplete(function(bytes:Bytes)
		{
			final ok:Bool = bytes != null && bytes.length > 0;
			if (ok)
				__cacheURL(url, bytes);
			__finishPending(url, ok ? bytes : null);
			if (ok)
				promise.complete(bytes);
			else
				promise.error('Cannot load URL: ' + url);
		}).onError(function(error:Dynamic)
		{
			__finishPending(url, null);
			promise.error('Cannot load URL: ' + url + ' (' + Std.string(request.responseStatus) + ')');
		});

		return promise.future;
	}

	public static function preloadURL(url:String):Future<Bytes>
	{
		return loadURLBytes(url);
	}

	public static function isURLCached(url:String):Bool
	{
		return __urlCache.exists(url);
	}

	public static function clearURLCache(?url:String):Void
	{
		if (url != null)
		{
			final bytes:Bytes = __urlCache.get(url);
			if (bytes != null)
			{
				__urlCacheSize -= bytes.length;
				__urlCache.remove(url);
				__urlCacheOrder.remove(url);
			}
			return;
		}
		__urlCache = [];
		__urlCacheOrder = [];
		__urlCacheSize = 0;
	}

	@:noCompletion private static function __finishPending(url:String, bytes:Bytes):Void
	{
		final waiting:Array<Bytes->Void> = __urlPending.get(url);
		__urlPending.remove(url);
		if (waiting != null)
		{
			for (callback in waiting)
				callback(bytes);
		}
	}

	@:noCompletion private static function __touchURL(url:String):Void
	{
		__urlCacheOrder.remove(url);
		__urlCacheOrder.push(url);
	}

	@:noCompletion private static function __cacheURL(url:String, bytes:Bytes):Void
	{
		if (!urlCacheEnabled || bytes == null || bytes.length > urlCacheLimit)
			return;
		if (__urlCache.exists(url))
		{
			__touchURL(url);
			return;
		}
		__urlCache.set(url, bytes);
		__urlCacheOrder.push(url);
		__urlCacheSize += bytes.length;
		while (__urlCacheSize > urlCacheLimit && __urlCacheOrder.length > 1)
		{
			final oldest:String = __urlCacheOrder.shift();
			final removed:Bytes = __urlCache.get(oldest);
			__urlCache.remove(oldest);
			if (removed != null)
				__urlCacheSize -= removed.length;
		}
	}

	#if sys
	@:noCompletion private static function __downloadSync(url:String):Bytes
	{
		var current:String = url;
		for (_ in 0...5)
		{
			final http:haxe.Http = new haxe.Http(current);
			final output:haxe.io.BytesOutput = new haxe.io.BytesOutput();
			var status:Int = 0;
			var location:String = null;
			var failed:Bool = false;
			http.cnxTimeout = urlTimeout / 1000;
			for (header in urlHeaders)
				http.setHeader(header.name, header.value);
			http.onStatus = function(value:Int) status = value;
			http.onError = function(_) failed = true;
			try
			{
				http.customRequest(false, output);
			}
			catch (_:Dynamic)
			{
				failed = true;
			}
			if (status >= 300 && status < 400)
			{
				location = http.responseHeaders == null ? null : http.responseHeaders.get('Location') ?? http.responseHeaders.get('location');
				if (location != null)
				{
					current = location;
					continue;
				}
			}
			if (failed || status < 200 || status >= 300)
				return null;
			return output.getBytes();
		}
		return null;
	}
	#end

	#if (js && html5 && lime_howlerjs)
	@:noCompletion private static function __createFromBytes(bytes:Bytes, preload:Bool):AudioBuffer
	{
		var codec = __getCodec(bytes);

		if (codec == null)
		{
			return null;
		}

		var audioBuffer = new AudioBuffer();
		audioBuffer.__srcObjectURL = URL.createObjectURL(new Blob([bytes.getData()], {type: codec}));
		audioBuffer.__srcHowl = new Howl({
			src: [audioBuffer.__srcObjectURL],
			format: [codec.substr("audio/".length)],
			preload: preload
		});

		return audioBuffer;
	}
	#end

	@:noCompletion private static function __getCodec(bytes:Bytes):String
	{
		var signature:String = null;

		try
		{
			signature = bytes.getString(0, 4);
		}
		catch (e:Dynamic)
		{
			// if the bytes don't represent a valid UTF-8 string, getString()
			// may throw an exception. in that case, we expect to end up in
			// the default switch case below where it tries to detect MP3.
		}

		switch (signature)
		{
			case "OggS":
				try
				{
					if (bytes.length >= 36 && bytes.getString(28, 8) == "OpusHead")
					{
						return "audio/opus";
					}
				}
				catch (e:Dynamic) {}

				return "audio/ogg";
			case "fLaC":
				return "audio/flac";
			case "RIFF" if (bytes.getString(8, 4) == "WAVE"):
				return "audio/wav";
			default:
				switch ([bytes.get(0), bytes.get(1), bytes.get(2)])
				{
					case [73, 68, 51] | [255, 251, _] | [255, 250, _] | [255, 243, _]: return "audio/mp3";
					default:
				}
		}

		Log.error("Unsupported sound format");

		return null;
	}

	#if (lime_cffi && lime_miniaudio && !macro)
	@:noCompletion private static function __createFromMADecoder(decoder:MADecoder, ?stream:Bool = false):AudioBuffer
	{
		if (decoder != null)
		{
			var frames:Int64 = decoder.get_length_in_pcm_frames();

			if (frames > 0)
			{
				var dataFormat:MADataFormat = decoder.get_data_format();

				if (stream)
				{
					var buffer:AudioBuffer = new AudioBuffer();
					buffer.frames = frames;
					buffer.sampleRate = dataFormat.sampleRate;
					buffer.channels = dataFormat.channels;
					buffer.format = dataFormat.format;
					buffer.__srcMADecoder = decoder;
					return buffer;
				}
				else
				{
					#if cpp
					// When we are not streaming and we are required to put these frames inside an buffer,
					// We cant use Int64 as the buffer's length as per Haxe's limitation,
					// And even if youd wanna go beyound the limit, at that point youd use streaming which doesnt have this issue anyway.
					var totalFrames:Int = Int64.toInt(frames);

					var bytesPerSample:Int = MAHelpers.get_bytes_per_sample(dataFormat.format);

					var dataBuffer:ArrayBufferView = null;

					switch (dataFormat.format)
					{
						case U8:
							dataBuffer = new UInt8Array(Bytes.alloc(totalFrames * dataFormat.channels * bytesPerSample));
						case S16:
							dataBuffer = new Int16Array(Bytes.alloc(totalFrames * dataFormat.channels * bytesPerSample));
						case S32:
							dataBuffer = new Int32Array(Bytes.alloc(totalFrames * dataFormat.channels * bytesPerSample));
						case F32:
							dataBuffer = new Float32Array(Bytes.alloc(totalFrames * dataFormat.channels * bytesPerSample));
						default:
							Log.error('Unsupported audio buffer format: ${MAHelpers.get_format_name(dataFormat.format)}');
					}

					if (dataBuffer != null && decoder.read_pcm_frames(Pointer.ofArray(dataBuffer.buffer.getData()), totalFrames) > 0)
					{
						decoder.uninit();
						decoder = null;

						var buffer:AudioBuffer = new AudioBuffer();
						buffer.frames = frames;
						buffer.sampleRate = dataFormat.sampleRate;
						buffer.channels = dataFormat.channels;
						buffer.format = dataFormat.format;
						buffer.data = dataBuffer;
						return buffer;
					}
					#end
				}
			}

			decoder.uninit();
			decoder = null;
		}

		return null;
	}

	@:noCompletion private static function localThreadPool_doWork(state:Dynamic, output:WorkOutput):Void
	{
		var decoder:MADecoder = null;

		if (state.path != null)
		{
			decoder = MADecoder.init_file(state.path, MADecoderConfig.init(S16, 0, 0));
		}
		else if (state.bytes != null)
		{
			decoder = MADecoder.init_memory(state.bytes, MADecoderConfig.init(S16, 0, 0));
		}

		if (decoder != null)
		{
			var audioBuffer:AudioBuffer = __createFromMADecoder(decoder);

			if (audioBuffer != null)
			{
				output.sendComplete({
					state: state,
					audioBuffer: audioBuffer
				});

				return;
			}
		}

		output.sendError({
			state: state,
			message: "Cannot load file: " + state.path
		});
	}

	@:noCompletion private static function localThreadPool_onComplete(data:Dynamic):Void
	{
		data.state.promise.complete(data.audioBuffer);
	}

	@:noCompletion private static function localThreadPool_onError(data:Dynamic):Void
	{
		data.state.promise.error(data.message);
	}
	#end

	// Get & Set Methods
	#if lime_miniaudio
	@:noCompletion private function get_bitsPerSample():Int
	{
		return switch (format)
		{
			case U8: 8;
			case S16: 16;
			case S24: 24;
			case S32: 32;
			case F32: 32;
			default: 0;
		}
	}
	#end
}
