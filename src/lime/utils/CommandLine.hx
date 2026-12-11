package lime.utils;

class CommandLine
{
	public var positional(default, null):Array<String> = [];
	public var options(default, null):Map<String, Array<String>> = new Map();

	public function new(?args:Array<String>, ?valueOptions:Array<String>)
	{
		if (args == null)
		{
			#if sys
			args = Sys.args();
			#else
			args = [];
			#end
		}
		var takesValue:Array<String> = valueOptions != null ? valueOptions : [];
		var i:Int = 0;
		var onlyPositional:Bool = false;
		while (i < args.length)
		{
			var arg:String = args[i];
			i++;
			if (onlyPositional || arg == "-" || !StringTools.startsWith(arg, "-"))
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
				var body:String = arg.substr(2);
				var equals:Int = body.indexOf("=");
				if (equals >= 0)
				{
					add(body.substr(0, equals), body.substr(equals + 1));
				}
				else if (StringTools.startsWith(body, "no-") && takesValue.indexOf(body) < 0)
				{
					add(body.substr(3), "false");
				}
				else if (takesValue.indexOf(body) >= 0 && i < args.length)
				{
					add(body, args[i]);
					i++;
				}
				else
					add(body, "true");
				continue;
			}
			var flags:String = arg.substr(1);
			var equals:Int = flags.indexOf("=");
			if (equals >= 0)
			{
				add(flags.substr(0, equals), flags.substr(equals + 1));
				continue;
			}
			for (index in 0...flags.length)
			{
				var flag:String = flags.charAt(index);
				if (takesValue.indexOf(flag) >= 0)
				{
					var rest:String = flags.substr(index + 1);
					if (rest.length > 0) add(flag, rest);
					else if (i < args.length)
					{
						add(flag, args[i]);
						i++;
					}
					else
						add(flag, "");
					break;
				}
				add(flag, "true");
			}
		}
	}

	function add(name:String, value:String):Void
	{
		var list:Array<String> = options.get(name);
		if (list == null)
		{
			list = [];
			options.set(name, list);
		}
		list.push(value);
	}

	public function has(name:String, ?alias:String):Bool
	{
		return options.exists(name) || (alias != null && options.exists(alias));
	}

	public function get(name:String, ?alias:String, ?fallback:String):Null<String>
	{
		var list:Array<String> = options.get(name);
		if (list == null && alias != null) list = options.get(alias);
		return list != null && list.length > 0 ? list[list.length - 1] : fallback;
	}

	public function getAll(name:String, ?alias:String):Array<String>
	{
		var result:Array<String> = [];
		var first:Array<String> = options.get(name);
		if (first != null) result = result.concat(first);
		if (alias != null)
		{
			var second:Array<String> = options.get(alias);
			if (second != null) result = result.concat(second);
		}
		return result;
	}

	public function flag(name:String, ?alias:String, fallback:Bool = false):Bool
	{
		var value:Null<String> = get(name, alias);
		if (value == null) return fallback;
		return switch (value.toLowerCase())
		{
			case "false", "0", "no", "off": false;
			default: true;
		}
	}

	public function int(name:String, ?alias:String, fallback:Int = 0):Int
	{
		var value:Null<String> = get(name, alias);
		var parsed:Null<Int> = value != null ? Std.parseInt(value) : null;
		return parsed != null ? parsed : fallback;
	}

	public function float(name:String, ?alias:String, fallback:Float = 0):Float
	{
		var value:Null<String> = get(name, alias);
		if (value == null) return fallback;
		var parsed:Float = Std.parseFloat(value);
		return Math.isNaN(parsed) ? fallback : parsed;
	}
}
