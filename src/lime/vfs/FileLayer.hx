package lime.vfs;

import haxe.io.Bytes;

class FileLayer
{
	public var name:String;

	public var mountPoint(default, null):String = "";

	public var priority(default, set):Int = 0;

	public var enabled(default, set):Bool = true;

	public var writable(default, null):Bool = false;

	@:noCompletion private var __system:VirtualFileSystem;
	@:noCompletion private var __order:Int = 0;

	private function new(name:String)
	{
		this.name = name;
	}

	public function find(path:String, ignoreCase:Bool):Null<String>
	{
		return null;
	}

	public function findFolder(path:String, ignoreCase:Bool):Null<String>
	{
		return null;
	}

	public function getBytes(path:String):Null<Bytes>
	{
		return null;
	}

	public function getSize(path:String):Int
	{
		return -1;
	}

	public function getTime(path:String):Float
	{
		return 0;
	}

	public function getRealPath(path:String):Null<String>
	{
		return null;
	}

	public function files():Array<String>
	{
		return [];
	}

	public function save(path:String, bytes:Bytes):Bool
	{
		return false;
	}

	public function delete(path:String):Bool
	{
		return false;
	}

	public function refresh():Bool
	{
		return false;
	}

	public function close():Void {}

	public function toString():String
	{
		return Type.getClassName(Type.getClass(this)).split(".").pop() + "(" + name + (mountPoint == "" ? "" : " at " + mountPoint) + ")";
	}

	@:noCompletion private function set_priority(value:Int):Int
	{
		if (value != priority)
		{
			priority = value;
			if (__system != null) @:privateAccess __system.__sort();
		}
		return value;
	}

	@:noCompletion private function set_enabled(value:Bool):Bool
	{
		if (value != enabled)
		{
			enabled = value;
			if (__system != null) @:privateAccess __system.__changed();
		}
		return value;
	}
}
