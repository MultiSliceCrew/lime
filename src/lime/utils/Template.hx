package lime.utils;

class Template
{
	public static var filters:Map<String, (String, Array<String>) -> String> = [
		"upper" => (value, _) -> value.toUpperCase(),
		"lower" => (value, _) -> value.toLowerCase(),
		"trim" => (value, _) -> StringTools.trim(value),
		"capitalize" => (value, _) -> value.length == 0 ? value : value.charAt(0).toUpperCase() + value.substr(1),
		"default" => (value, args) -> value.length == 0 && args.length > 0 ? args[0] : value,
		"pad" => (value, args) -> args.length == 0 ? value : StringTools.lpad(value, args.length > 1 ? args[1] : " ", Std.parseInt(args[0]) ?? 0),
		"rpad" => (value, args) -> args.length == 0 ? value : StringTools.rpad(value, args.length > 1 ? args[1] : " ", Std.parseInt(args[0]) ?? 0),
		"truncate" => (value, args) ->
		{
			var limit:Int = args.length > 0 ? (Std.parseInt(args[0]) ?? value.length) : value.length;
			value.length <= limit ? value : value.substr(0, Std.int(Math.max(0, limit - 1))) + "…";
		},
		"bytes" => (value, _) -> Format.bytes(Std.parseFloat(value)),
		"number" => (value, args) -> Format.number(Std.parseFloat(value), args.length > 0 ? (Std.parseInt(args[0]) ?? 0) : 0),
		"time" => (value, _) -> Format.duration(Std.parseFloat(value))
	];

	public static function render(template:String, values:Dynamic, ?missing:String):String
	{
		if (template == null) return "";
		var result:StringBuf = new StringBuf();
		var i:Int = 0;
		while (i < template.length)
		{
			var open:Int = template.indexOf("{", i);
			if (open < 0)
			{
				result.add(template.substr(i));
				break;
			}
			if (open + 1 < template.length && template.charAt(open + 1) == "{")
			{
				result.add(template.substring(i, open + 1));
				i = open + 2;
				continue;
			}
			var close:Int = template.indexOf("}", open);
			if (close < 0)
			{
				result.add(template.substr(i));
				break;
			}
			result.add(template.substring(i, open));
			var expression:String = template.substring(open + 1, close);
			result.add(evaluate(expression, values, missing != null ? missing : template.substring(open, close + 1)));
			i = close + 1;
		}
		return result.toString();
	}

	static function evaluate(expression:String, values:Dynamic, missing:String):String
	{
		var parts:Array<String> = expression.split("|");
		var path:String = StringTools.trim(parts.shift());
		var value:Dynamic = lookup(values, path);
		var text:String = value == null ? null : Std.string(value);
		if (text == null)
		{
			var fallback:Bool = false;
			for (part in parts)
				if (StringTools.startsWith(StringTools.trim(part), "default")) fallback = true;
			if (!fallback) return missing;
			text = "";
		}
		for (part in parts)
		{
			var pieces:Array<String> = StringTools.trim(part).split(":");
			var name:String = pieces.shift();
			var filter = filters.get(name);
			if (filter != null) text = filter(text, pieces);
		}
		return text;
	}

	static function lookup(values:Dynamic, path:String):Dynamic
	{
		if (values == null || path.length == 0) return null;
		var current:Dynamic = values;
		for (key in path.split("."))
		{
			if (current == null) return null;
			if (Std.isOfType(current, haxe.ds.StringMap)) current = (current : Map<String, Dynamic>).get(key);
			else if (Std.isOfType(current, Array))
			{
				var index:Null<Int> = Std.parseInt(key);
				var list:Array<Dynamic> = current;
				current = index != null && index >= 0 && index < list.length ? list[index] : null;
			}
			else
				current = Reflect.field(current, key);
		}
		return current;
	}
}
