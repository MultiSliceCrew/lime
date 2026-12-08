package lime.system;

#if sys
import haxe.Json;
import haxe.Timer;
import haxe.io.Bytes;
import haxe.io.Path;

class Storage
{
	static var opened:Map<String, Storage> = new Map();

	public var path(default, null):String;
	public var dirty(default, null):Bool = false;
	public var autoFlush:Bool = true;
	public var flushDelay:Int = 500;
	public var keepBackup:Bool = true;
	public var loadedFromBackup(default, null):Bool = false;

	var data:Map<String, Dynamic> = new Map();
	var timer:Null<Timer> = null;

	public static function open(name:String, ?directory:String):Storage
	{
		final folder:String = directory ?? System.applicationStorageDirectory;
		final file:String = Path.join([folder, name + ".json"]);
		var storage = opened.get(file);
		if (storage == null)
		{
			storage = new Storage(file);
			opened.set(file, storage);
		}
		return storage;
	}

	public static function flushAll():Void
	{
		for (storage in opened)
			storage.flush();
	}

	public function new(path:String)
	{
		this.path = path;
		reload();
	}

	public function reload():Void
	{
		data = new Map();
		loadedFromBackup = false;
		var bytes:Null<Bytes> = AtomicFile.loadChecked(path);
		if (bytes != null)
		{
			loadedFromBackup = !AtomicFile.isValid(path);
		}
		else
		{
			final raw:Null<Bytes> = AtomicFile.getBytes(path);
			if (raw != null && !(raw.length >= 4 && raw.getInt32(0) == 0x3146414C)) bytes = raw;
		}
		if (bytes == null) return;
		try
		{
			final parsed:Dynamic = Json.parse(bytes.toString());
			for (field in Reflect.fields(parsed))
				data.set(field, Reflect.field(parsed, field));
		}
		catch (_:Dynamic) {}
	}

	public function get<T>(key:String, ?fallback:T):T
	{
		return data.exists(key) ? data.get(key) : fallback;
	}

	public function getInt(key:String, fallback:Int = 0):Int
	{
		final value:Dynamic = data.get(key);
		return Std.isOfType(value, Int) ? value : (Std.isOfType(value, Float) ? Std.int(value) : fallback);
	}

	public function getFloat(key:String, fallback:Float = 0):Float
	{
		final value:Dynamic = data.get(key);
		return Std.isOfType(value, Float) || Std.isOfType(value, Int) ? value : fallback;
	}

	public function getBool(key:String, fallback:Bool = false):Bool
	{
		final value:Dynamic = data.get(key);
		return Std.isOfType(value, Bool) ? value : fallback;
	}

	public function getString(key:String, fallback:String = ""):String
	{
		final value:Dynamic = data.get(key);
		return Std.isOfType(value, String) ? value : fallback;
	}

	public function set(key:String, value:Dynamic):Void
	{
		data.set(key, value);
		markDirty();
	}

	public function has(key:String):Bool
	{
		return data.exists(key);
	}

	public function remove(key:String):Bool
	{
		final removed:Bool = data.remove(key);
		if (removed) markDirty();
		return removed;
	}

	public function clear():Void
	{
		data.clear();
		markDirty();
	}

	public function keys():Array<String>
	{
		return [for (key in data.keys()) key];
	}

	public function flush():Bool
	{
		cancelTimer();
		if (!dirty) return true;
		final output:Dynamic = {};
		for (key => value in data)
			Reflect.setField(output, key, value);
		final saved:Bool = AtomicFile.saveChecked(path, Bytes.ofString(Json.stringify(output)), keepBackup);
		if (saved) dirty = false;
		return saved;
	}

	public function close():Void
	{
		flush();
		opened.remove(path);
	}

	function markDirty():Void
	{
		dirty = true;
		if (!autoFlush) return;
		if (flushDelay <= 0)
		{
			flush();
			return;
		}
		if (timer != null) return;
		timer = Timer.delay(() ->
		{
			timer = null;
			flush();
		}, flushDelay);
	}

	function cancelTimer():Void
	{
		if (timer == null) return;
		timer.stop();
		timer = null;
	}
}
#end
