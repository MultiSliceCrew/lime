package lime.net;

import haxe.Timer;
import lime.app.Application;
import lime.app.Event;
#if (android && !macro)
import lime.system.JNI;
#end

enum abstract ConnectionType(Int) from Int to Int
{
	var UNKNOWN = -1;
	var NONE = 0;
	var WIFI = 1;
	var CELLULAR = 2;
	var ETHERNET = 3;
	var VPN = 4;
	var BLUETOOTH = 5;
	var OTHER = 6;

	public function toString():String
	{
		return switch ((cast this : ConnectionType))
		{
			case NONE: "none";
			case WIFI: "wifi";
			case CELLULAR: "cellular";
			case ETHERNET: "ethernet";
			case VPN: "vpn";
			case BLUETOOTH: "bluetooth";
			case OTHER: "other";
			default: "unknown";
		}
	}
}

class Connectivity
{
	public static var onChange(default, null):Event<Bool->ConnectionType->Void> = new Event<Bool->ConnectionType->Void>();

	public static var supported(get, never):Bool;
	public static var online(get, never):Bool;
	public static var type(get, never):ConnectionType;
	public static var metered(get, never):Bool;
	public static var downstreamKbps(get, never):Int;
	public static var monitoring(default, null):Bool = false;

	public static var probeURL:String = "https://clients3.google.com/generate_204";
	public static var pollInterval:Float = 1;

	static var lastOnline:Null<Bool> = null;
	static var lastType:ConnectionType = UNKNOWN;
	static var lastVersion:Int = -1;
	static var nextPoll:Float = 0;
	static var probeOnline:Null<Bool> = null;

	#if (android && !macro)
	static inline final CLASS:String = "org/haxe/lime/Connectivity";
	static var methods:Map<String, Dynamic> = new Map();

	static function call(name:String, signature:String, ?args:Array<Dynamic>):Dynamic
	{
		try
		{
			var key:String = name + signature;
			var method:Dynamic = methods.get(key);
			if (method == null)
			{
				method = JNI.createStaticMethod(CLASS, name, signature);
				methods.set(key, method);
			}
			return method == null ? null : Reflect.callMethod(null, method, args == null ? [] : args);
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
	#end

	public static function startMonitoring():Void
	{
		if (monitoring || Application.current == null) return;
		monitoring = true;
		#if (android && !macro)
		call("startMonitoring", "()Z");
		#end
		lastOnline = online;
		lastType = type;
		nextPoll = Timer.stamp() + pollInterval;
		Application.current.onUpdate.add(update);
	}

	public static function stopMonitoring():Void
	{
		if (!monitoring) return;
		monitoring = false;
		#if (android && !macro)
		call("stopMonitoring", "()V");
		#end
		if (Application.current != null) Application.current.onUpdate.remove(update);
	}

	public static function check(callback:Bool->Void, timeout:Int = 5000):Void
	{
		var request:HTTPRequest<haxe.io.Bytes> = new HTTPRequest<haxe.io.Bytes>(probeURL);
		request.method = HEAD;
		request.timeout = timeout;
		request.load().onComplete(function(_)
		{
			probeOnline = true;
			callback(true);
		}).onError(function(_)
		{
			var status:Int = request.responseStatus;
			var reached:Bool = status > 0;
			probeOnline = reached;
			callback(reached);
		});
	}

	static function update(_:Float):Void
	{
		var now:Float = Timer.stamp();
		#if (android && !macro)
		var version:Null<Int> = call("getVersion", "()I");
		var changed:Bool = version != null && version != lastVersion;
		if (version != null) lastVersion = version;
		if (!changed && now < nextPoll) return;
		#else
		if (now < nextPoll) return;
		#end
		nextPoll = now + pollInterval;

		var isOnline:Bool = online;
		var currentType:ConnectionType = type;
		if (isOnline != lastOnline || currentType != lastType)
		{
			lastOnline = isOnline;
			lastType = currentType;
			onChange.dispatch(isOnline, currentType);
		}
	}

	static function get_supported():Bool
	{
		#if (android && !macro)
		var value:Null<Bool> = call("isSupported", "()Z");
		return value == true;
		#else
		return false;
		#end
	}

	static function get_online():Bool
	{
		#if (android && !macro)
		var value:Null<Bool> = call("isOnline", "()Z");
		if (value != null) return value;
		#end
		return probeOnline != false;
	}

	static function get_type():ConnectionType
	{
		#if (android && !macro)
		var value:Null<Int> = call("getType", "()I");
		if (value != null) return value;
		#end
		return probeOnline == false ? NONE : UNKNOWN;
	}

	static function get_metered():Bool
	{
		#if (android && !macro)
		var value:Null<Bool> = call("isMetered", "()Z");
		if (value != null) return value;
		#end
		return false;
	}

	static function get_downstreamKbps():Int
	{
		#if (android && !macro)
		var value:Null<Int> = call("getDownstreamKbps", "()I");
		if (value != null) return value;
		#end
		return -1;
	}
}
