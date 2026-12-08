package lime.system;

class CommandArgs
{
	public var raw(default, null):Array<String>;
	public var positional(default, null):Array<String> = [];
	public var flags(default, null):Map<String, Array<String>> = new Map();

	public function new(?args:Array<String>)
	{
		raw = args != null ? args.copy() : defaultArgs();
		parse();
	}

	public static function defaultArgs():Array<String>
	{
		#if sys
		return Sys.args();
		#elseif js
		var result:Array<String> = [];
		try
		{
			var search:String = js.Browser.location.search;
			if (search.length > 1)
			{
				for (pair in search.substr(1).split("&"))
				{
					if (pair.length == 0) continue;
					var index = pair.indexOf("=");
					if (index < 0) result.push("--" + StringTools.urlDecode(pair));
					else result.push("--" + StringTools.urlDecode(pair.substr(0, index)) + "=" + StringTools.urlDecode(pair.substr(index + 1)));
				}
			}
		}
		catch (e:Dynamic) {}
		return result;
		#else
		return [];
		#end
	}

	public function has(name:String):Bool
	{
		return flags.exists(normalize(name));
	}

	public function get(name:String, ?defaultValue:String):Null<String>
	{
		var values = flags.get(normalize(name));
		if (values == null || values.length == 0) return defaultValue;
		var value = values[values.length - 1];
		return value == null ? defaultValue : value;
	}

	public function getAll(name:String):Array<String>
	{
		var values = flags.get(normalize(name));
		return values == null ? [] : [for (value in values) if (value != null) value];
	}

	public function getInt(name:String, defaultValue:Int = 0):Int
	{
		var value = get(name);
		var parsed = value != null ? Std.parseInt(value) : null;
		return parsed != null ? parsed : defaultValue;
	}

	public function getFloat(name:String, defaultValue:Float = 0):Float
	{
		var value = get(name);
		if (value == null) return defaultValue;
		var parsed = Std.parseFloat(value);
		return Math.isNaN(parsed) ? defaultValue : parsed;
	}

	public function getBool(name:String, defaultValue:Bool = false):Bool
	{
		if (!has(name)) return defaultValue;
		var value = get(name);
		if (value == null) return true;
		return switch (value.toLowerCase())
		{
			case "0" | "false" | "no" | "off": false;
			default: true;
		}
	}

	public function toString():String
	{
		return raw.join(" ");
	}

	static inline function normalize(name:String):String
	{
		while (StringTools.startsWith(name, "-"))
			name = name.substr(1);
		return name.toLowerCase();
	}

	function addFlag(name:String, value:Null<String>):Void
	{
		var key = normalize(name);
		var values = flags.get(key);
		if (values == null)
		{
			values = [];
			flags.set(key, values);
		}
		values.push(value);
	}

	function parse():Void
	{
		var i = 0;
		var onlyPositional = false;
		while (i < raw.length)
		{
			var arg = raw[i];
			i++;
			if (onlyPositional || arg.length < 2 || arg.charAt(0) != "-")
			{
				positional.push(arg);
				continue;
			}
			if (arg == "--")
			{
				onlyPositional = true;
				continue;
			}
			if (StringTools.startsWith(arg, "--"))
			{
				var index = arg.indexOf("=");
				if (index > 2)
				{
					addFlag(arg.substr(2, index - 2), arg.substr(index + 1));
				}
				else if (StringTools.startsWith(arg, "--no-"))
				{
					addFlag(arg.substr(5), "false");
				}
				else if (i < raw.length && !StringTools.startsWith(raw[i], "-"))
				{
					addFlag(arg, raw[i]);
					i++;
				}
				else
				{
					addFlag(arg, null);
				}
				continue;
			}
			var short = arg.substr(1);
			if (short.length == 1 && i < raw.length && !StringTools.startsWith(raw[i], "-"))
			{
				addFlag(short, raw[i]);
				i++;
			}
			else
			{
				for (c in 0...short.length)
					addFlag(short.charAt(c), null);
			}
		}
	}
}
