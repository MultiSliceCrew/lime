package lime.system;

import haxe.Serializer;
import haxe.Timer;
import haxe.Unserializer;
import haxe.io.Bytes;
import lime.app.Application;
import lime.app.Event;

class SaveData
{
	public var name(default, null):String;
	public var path(default, null):String;
	public var version(default, null):Int;
	public var data(default, null):Dynamic;
	public var dirty(default, null):Bool = false;
	public var loadedFrom(default, null):String = "";
	public var lastError(default, null):String = "";

	public var autoSaveDelay:Float = 2;
	public var rollingBackups:Int = 3;
	public var backupInterval:Float = 600;

	public var onSave(default, null):Event<Bool->Void> = new Event<Bool->Void>();
	public var onRecovered(default, null):Event<String->Void> = new Event<String->Void>();
	public var onMigrate(default, null):Event<Int->Int->Void> = new Event<Int->Int->Void>();

	var migrations:Map<Int, Dynamic->Dynamic> = new Map();
	var saveAt:Float = -1;
	var lastRotate:Float = -1;
	var listening:Bool = false;

	public function new(name:String, version:Int = 1, ?folder:String)
	{
		this.name = name;
		this.version = version;
		var base:String = folder != null ? folder : System.applicationStorageDirectory;
		if (base == null) base = "";
		path = haxe.io.Path.join([base, name + ".sav"]);
		data = {};
	}

	public function migrate(fromVersion:Int, upgrade:Dynamic->Dynamic):SaveData
	{
		migrations.set(fromVersion, upgrade);
		return this;
	}

	public function load():Bool
	{
		#if sys
		var candidates:Array<String> = [path, path + ".bak"];
		for (i in 1...rollingBackups + 1)
			candidates.push(path + "." + i);

		for (candidate in candidates)
		{
			var payload:Null<Bytes> = null;
			try
			{
				if (!sys.FileSystem.exists(candidate)) continue;
				payload = AtomicFile.loadChecked(candidate);
			}
			catch (e:Dynamic)
			{
				payload = null;
			}
			if (payload == null) continue;

			var parsed:Null<{version:Int, data:Dynamic}> = decode(payload);
			if (parsed == null) continue;

			data = upgrade(parsed.version, parsed.data);
			loadedFrom = candidate;
			dirty = parsed.version != version;
			if (candidate != path) onRecovered.dispatch(candidate);
			return true;
		}
		#end
		data = {};
		loadedFrom = "";
		return false;
	}

	public function get(key:String, ?fallback:Dynamic):Dynamic
	{
		return Reflect.hasField(data, key) ? Reflect.field(data, key) : fallback;
	}

	public function has(key:String):Bool
	{
		return Reflect.hasField(data, key);
	}

	public function set(key:String, value:Dynamic):Void
	{
		Reflect.setField(data, key, value);
		markDirty();
	}

	public function remove(key:String):Bool
	{
		var removed:Bool = Reflect.deleteField(data, key);
		if (removed) markDirty();
		return removed;
	}

	public function keys():Array<String>
	{
		return Reflect.fields(data);
	}

	public function replace(value:Dynamic):Void
	{
		data = value != null ? value : {};
		markDirty();
	}

	public function markDirty():Void
	{
		dirty = true;
		if (autoSaveDelay < 0) return;
		saveAt = Timer.stamp() + autoSaveDelay;
		listen();
	}

	public function flush(force:Bool = false):Bool
	{
		if (!dirty && !force) return true;
		saveAt = -1;
		#if sys
		var payload:Bytes = encode();
		rotate();
		var ok:Bool = AtomicFile.saveChecked(path, payload, true);
		if (ok)
		{
			dirty = false;
			lastError = "";
		}
		else
		{
			lastError = "Could not write " + path;
		}
		onSave.dispatch(ok);
		return ok;
		#else
		onSave.dispatch(false);
		return false;
		#end
	}

	public function erase():Void
	{
		data = {};
		dirty = false;
		#if sys
		var files:Array<String> = [path, path + ".bak", path + ".tmp"];
		for (i in 1...rollingBackups + 1)
			files.push(path + "." + i);
		for (file in files)
		{
			try
			{
				if (sys.FileSystem.exists(file)) sys.FileSystem.deleteFile(file);
			}
			catch (e:Dynamic) {}
		}
		#end
	}

	public function close():Void
	{
		flush();
		if (listening && Application.current != null)
		{
			Application.current.onUpdate.remove(update);
			Application.current.onExit.remove(onExit);
		}
		listening = false;
	}

	public function export():String
	{
		return Serializer.run({version: version, data: data});
	}

	public function importFrom(content:String):Bool
	{
		try
		{
			var parsed:Dynamic = new Unserializer(content).unserialize();
			if (parsed == null || parsed.version == null) return false;
			data = upgrade(parsed.version, parsed.data);
			markDirty();
			return true;
		}
		catch (e:Dynamic)
		{
			lastError = Std.string(e);
			return false;
		}
	}

	function upgrade(from:Int, value:Dynamic):Dynamic
	{
		var current:Int = from;
		var result:Dynamic = value != null ? value : {};
		while (current < version)
		{
			var step:Null<Dynamic->Dynamic> = migrations.get(current);
			if (step != null)
			{
				var next:Dynamic = step(result);
				if (next != null) result = next;
			}
			onMigrate.dispatch(current, current + 1);
			current++;
		}
		return result;
	}

	function encode():Bytes
	{
		return Bytes.ofString(export());
	}

	function decode(bytes:Bytes):Null<{version:Int, data:Dynamic}>
	{
		try
		{
			var parsed:Dynamic = new Unserializer(bytes.toString()).unserialize();
			if (parsed == null || parsed.version == null) return null;
			return {version: parsed.version, data: parsed.data};
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}

	function rotate():Void
	{
		#if sys
		if (rollingBackups <= 0) return;
		var now:Float = Timer.stamp();
		if (lastRotate >= 0 && now - lastRotate < backupInterval) return;
		lastRotate = now;
		try
		{
			if (!sys.FileSystem.exists(path) || !AtomicFile.isValid(path)) return;
			var oldest:String = path + "." + rollingBackups;
			if (sys.FileSystem.exists(oldest)) sys.FileSystem.deleteFile(oldest);
			var i:Int = rollingBackups - 1;
			while (i >= 1)
			{
				var from:String = path + "." + i;
				if (sys.FileSystem.exists(from)) sys.FileSystem.rename(from, path + "." + (i + 1));
				i--;
			}
			sys.io.File.copy(path, path + ".1");
		}
		catch (e:Dynamic) {}
		#end
	}

	function listen():Void
	{
		if (listening || Application.current == null) return;
		listening = true;
		Application.current.onUpdate.add(update);
		Application.current.onExit.add(onExit);
	}

	function update(_:Float):Void
	{
		if (saveAt > 0 && Timer.stamp() >= saveAt) flush();
	}

	function onExit(_:Int):Void
	{
		flush();
	}
}
