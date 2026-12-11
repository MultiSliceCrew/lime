package lime.net;

class QueryString
{
	public static function parse(text:String):Map<String, Array<String>>
	{
		final result:Map<String, Array<String>> = [];
		if (text == null) return result;
		var query = text;
		final question = query.indexOf("?");
		if (question >= 0) query = query.substr(question + 1);
		final hash = query.indexOf("#");
		if (hash >= 0) query = query.substr(0, hash);
		for (pair in query.split("&"))
		{
			if (pair.length == 0) continue;
			final eq = pair.indexOf("=");
			final key = decode(eq >= 0 ? pair.substr(0, eq) : pair);
			final value = eq >= 0 ? decode(pair.substr(eq + 1)) : "";
			var list = result.get(key);
			if (list == null)
			{
				list = [];
				result.set(key, list);
			}
			list.push(value);
		}
		return result;
	}

	public static function get(text:String, key:String):Null<String>
	{
		final values = parse(text).get(key);
		return values != null && values.length > 0 ? values[0] : null;
	}

	public static function build(params:Dynamic):String
	{
		final parts:Array<String> = [];
		if (params == null) return "";
		if (Std.isOfType(params, haxe.Constraints.IMap))
		{
			final map:haxe.Constraints.IMap<Dynamic, Dynamic> = cast params;
			final keys = [for (k in map.keys()) Std.string(k)];
			keys.sort(Reflect.compare);
			for (key in keys)
				append(parts, key, map.get(key));
		}
		else
		{
			final keys = Reflect.fields(params);
			keys.sort(Reflect.compare);
			for (key in keys)
				append(parts, key, Reflect.field(params, key));
		}
		return parts.join("&");
	}

	public static function withParams(url:String, params:Dynamic):String
	{
		final query = build(params);
		if (query.length == 0) return url;
		final hash = url.indexOf("#");
		final base = hash >= 0 ? url.substr(0, hash) : url;
		final fragment = hash >= 0 ? url.substr(hash) : "";
		return base + (base.indexOf("?") >= 0 ? (StringTools.endsWith(base, "?") || StringTools.endsWith(base, "&") ? "" : "&") : "?") + query + fragment;
	}

	public static function encode(value:String):String
	{
		return StringTools.urlEncode(value);
	}

	public static function decode(value:String):String
	{
		final plain = StringTools.replace(value, "+", " ");
		try
		{
			final decoded = StringTools.urlDecode(plain);
			return decoded != null ? decoded : plain;
		}
		catch (e:Dynamic)
		{
			return plain;
		}
	}

	static function append(parts:Array<String>, key:String, value:Dynamic):Void
	{
		if (value == null) return;
		if (Std.isOfType(value, Array))
		{
			for (item in (value : Array<Dynamic>))
				if (item != null) parts.push(encode(key) + "=" + encode(Std.string(item)));
			return;
		}
		parts.push(encode(key) + "=" + encode(Std.string(value)));
	}
}
