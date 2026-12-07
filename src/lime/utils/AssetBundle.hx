package lime.utils;

import haxe.io.Bytes;
import haxe.io.BytesInput;
import haxe.io.Input;
import haxe.zip.Reader;

import lime.app.Future;
import lime.utils.Bytes as LimeBytes;

#if sys
import sys.io.File;
#end

class AssetBundle
{
	public var data:Map<String, Bytes>;
	public var paths:Array<String>;

	public function new()
	{
		// compressed = new Map();
		data = new Map();
		paths = new Array();
	}

	/**
		The bundle in the zip `bytes` hold, or `null` when they aren't a zip.
	**/
	public static function fromBytes(bytes:Bytes):AssetBundle
	{
		return __extractBundle(new BytesInput(bytes));
	}

	/**
		The bundle in the zip file at `path`, or `null` when it can't be read as one.
	**/
	public static function fromFile(path:String):AssetBundle
	{
		var bytes = LimeBytes.fromFile(path);

		if (bytes == null)
		{
			return null;
		}

		return __extractBundle(new BytesInput(bytes));
	}

	/**
		Reads the bundle in the zip `bytes` hold. The future fails, saying why, when they aren't a zip.
	**/
	public static function loadFromBytes(bytes:Bytes):Future<AssetBundle>
	{
		#if (js && html5)
		try
		{
			return Future.withValue(fromBytes(bytes));
		}
		catch (e:Dynamic)
		{
			return cast Future.withError("Not a zip file: " + Std.string(e));
		}
		#else
		return Future.ofWork(function():AssetBundle
		{
			try
			{
				return fromBytes(bytes);
			}
			catch (e:Dynamic)
			{
				throw "Not a zip file: " + Std.string(e);
			}
		});
		#end
	}

	public static function loadFromFile(path:String):Future<AssetBundle>
	{
		#if (js && html5)
		return LimeBytes.loadFromFile(path).then(loadFromBytes);
		#else
		return Future.ofWork(fromFile.bind(path));
		#end
	}

	@:noCompletion private static function __extractBundle(input:Input):AssetBundle
	{
		var entries = Reader.readZip(input);

		var bundle = new AssetBundle();

		for (entry in entries)
		{
			if (entry.compressed)
			{
				var bytes:LimeBytes = entry.data;
				bundle.data.set(entry.fileName, bytes.decompress(DEFLATE));

				// Let go of the compressed data once inflated, rather than keeping
				// the whole zip until every entry is
				entry.data = null;
			}
			else
			{
				bundle.data.set(entry.fileName, entry.data);
			}
			bundle.paths.push(entry.fileName);
		}

		return bundle;
	}
}
