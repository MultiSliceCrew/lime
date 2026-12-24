package lime.system;

#if (android && !macro)
import haxe.Json;
import lime.system.JNI;
#end

class ExitInfo
{
	public static var last(get, never):ExitInfo;
	public static var savedReport(get, never):String;
	public static var folder(get, set):String;

	public var reason(default, null):ExitReason;
	public var description(default, null):String;
	public var date(default, null):Date;
	public var status(default, null):Int;
	public var foreground(default, null):Bool;
	public var memory(default, null):Float;
	public var failed(default, null):Bool;
	public var report(get, never):String;

	@:noCompletion private static var __history:Array<ExitInfo>;

	@:noCompletion private var __timestamp:String;

	@:noCompletion private function new() {}

	public static function history(max:Int = 8):Array<ExitInfo>
	{
		if (__history == null)
		{
			__history = __load();
		}

		return __history.slice(0, max);
	}

	public function toString():String
	{
		return reason.toString() + (description != "" ? ": " + description : "") + " (" + date.toString() + ")";
	}

	@:noCompletion private static function __load():Array<ExitInfo>
	{
		var list:Array<ExitInfo> = [];

		#if (android && !macro)
		try
		{
			var items:Array<Dynamic> = Json.parse(__call("getHistory", "(I)Ljava/lang/String;", [8]));

			for (item in items)
			{
				var info = new ExitInfo();
				info.reason = item.reason;
				info.description = item.description;
				info.date = Date.fromTime(Std.parseFloat(item.timestamp));
				info.status = item.status;
				info.foreground = item.foreground;
				info.memory = item.memory;
				info.failed = item.failed;
				info.__timestamp = item.timestamp;
				list.push(info);
			}
		}
		catch (e:Dynamic) {}
		#end

		return list;
	}

	#if (android && !macro)
	@:noCompletion private static function __call(name:String, signature:String, arguments:Array<Dynamic>):Dynamic
	{
		try
		{
			var method = JNI.createStaticMethod("org/haxe/lime/ExitReport", name, signature, false, true);
			return method != null ? Reflect.callMethod(null, method, arguments) : null;
		}
		catch (e:Dynamic)
		{
			return null;
		}
	}
	#end

	@:noCompletion private static function get_last():ExitInfo
	{
		var list = history(1);
		return list.length > 0 ? list[0] : null;
	}

	@:noCompletion private static function get_savedReport():String
	{
		#if (android && !macro)
		var path:String = __call("getSavedReport", "()Ljava/lang/String;", []);
		return path != null && path != "" ? path : null;
		#else
		return null;
		#end
	}

	@:noCompletion private static function get_folder():String
	{
		#if (android && !macro)
		return __call("getFolder", "()Ljava/lang/String;", []);
		#else
		return null;
		#end
	}

	@:noCompletion private static function set_folder(value:String):String
	{
		#if (android && !macro)
		__call("setFolder", "(Ljava/lang/String;)V", [value != null ? value : ""]);
		#end

		return value;
	}

	@:noCompletion private function get_report():String
	{
		#if (android && !macro)
		var text:String = __call("getReport", "(Ljava/lang/String;)Ljava/lang/String;", [__timestamp]);
		return text != null ? text : "";
		#else
		return "";
		#end
	}
}
