package lime.vfs;

import haxe.io.Bytes;

/**
	Files kept in memory: made while the game runs, downloaded, or used to replace others in a test.
**/
class MemoryLayer extends FileLayer
{
	@:noCompletion private var __files:Map<String, MemoryFile> = new Map();
	@:noCompletion private var __index:PathIndex = new PathIndex();

	public function new(name:String = "memory")
	{
		super(name);
		writable = true;
	}

	public override function find(path:String, ignoreCase:Bool):Null<String>
	{
		return __index.find(path, ignoreCase);
	}

	public override function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		return __index.findFolder(path, ignoreCase);
	}

	public override function getBytes(path:String):Null<Bytes>
	{
		var file = __files.get(path);
		return file == null ? null : file.bytes;
	}

	public override function getSize(path:String):Int
	{
		var file = __files.get(path);
		return file == null ? -1 : file.bytes.length;
	}

	public override function getTime(path:String):Float
	{
		var file = __files.get(path);
		return file == null ? 0 : file.time;
	}

	public override function files():Array<String>
	{
		return __index.files();
	}

	public override function save(path:String, bytes:Bytes):Bool
	{
		__files.set(path, {bytes: bytes, time: Date.now().getTime()});
		__index.add(path);
		return true;
	}

	public override function delete(path:String):Bool
	{
		if (!__files.remove(path)) return false;
		__index.remove(path);
		return true;
	}

	public function clear():Void
	{
		__files = new Map();
		__index = new PathIndex();
	}
}

private typedef MemoryFile =
{
	var bytes:Bytes;
	var time:Float;
}
