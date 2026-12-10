package lime.utils;

class Ini
{
	public var sections(default, null):Map<String, Map<String, String>> = new Map();
	public var order(default, null):Array<String> = [];

	public function new() {}

	public static function parse(text:String):Ini
	{
		var ini = new Ini();
		var section = "";
		if (text == null) return ini;
		for (raw in ~/\r\n|\r|\n/g.split(text))
		{
			var line = StringTools.trim(raw);
			if (line.length == 0 || StringTools.startsWith(line, ";") || StringTools.startsWith(line, "#")) continue;
			if (StringTools.startsWith(line, "[") && StringTools.endsWith(line, "]"))
			{
				section = StringTools.trim(line.substr(1, line.length - 2));
				ini.section(section);
				continue;
			}
			var equals = line.indexOf("=");
			if (equals < 0) continue;
			var key = StringTools.trim(line.substr(0, equals));
			var value = StringTools.trim(line.substr(equals + 1));
			if (value.length >= 2 && ((StringTools.startsWith(value, '"') && StringTools.endsWith(value, '"'))
				|| (StringTools.startsWith(value, "'") && StringTools.endsWith(value, "'"))))
				value = value.substr(1, value.length - 2);
			if (key.length > 0) ini.set(section, key, value);
		}
		return ini;
	}

	public function section(name:String):Map<String, String>
	{
		var values = sections.get(name);
		if (values == null)
		{
			values = new Map();
			sections.set(name, values);
			order.push(name);
		}
		return values;
	}

	public function has(section:String, key:String):Bool
	{
		var values = sections.get(section);
		return values != null && values.exists(key);
	}

	public function get(section:String, key:String, ?fallback:String):Null<String>
	{
		var values = sections.get(section);
		return values != null && values.exists(key) ? values.get(key) : fallback;
	}

	public function getInt(section:String, key:String, fallback:Int = 0):Int
	{
		var value = get(section, key);
		var parsed = value != null ? Std.parseInt(value) : null;
		return parsed != null ? parsed : fallback;
	}

	public function getFloat(section:String, key:String, fallback:Float = 0):Float
	{
		var value = get(section, key);
		if (value == null) return fallback;
		var parsed = Std.parseFloat(value);
		return Math.isNaN(parsed) ? fallback : parsed;
	}

	public function getBool(section:String, key:String, fallback:Bool = false):Bool
	{
		var value = get(section, key);
		if (value == null) return fallback;
		return switch (value.toLowerCase())
		{
			case "1", "true", "yes", "on": true;
			case "0", "false", "no", "off": false;
			default: fallback;
		}
	}

	public function set(section:String, key:String, value:Dynamic):Ini
	{
		this.section(section).set(key, Std.string(value));
		return this;
	}

	public function remove(section:String, ?key:String):Bool
	{
		if (key == null)
		{
			order.remove(section);
			return sections.remove(section);
		}
		var values = sections.get(section);
		return values != null && values.remove(key);
	}

	public function keys(section:String):Array<String>
	{
		var values = sections.get(section);
		if (values == null) return [];
		var result = [for (key in values.keys()) key];
		result.sort(Reflect.compare);
		return result;
	}

	public function stringify():String
	{
		var buffer = new StringBuf();
		var first = true;
		for (name in order)
		{
			var values = sections.get(name);
			if (values == null) continue;
			var names = keys(name);
			if (name.length == 0 && names.length == 0) continue;
			if (!first) buffer.add("\n");
			first = false;
			if (name.length > 0) buffer.add('[$name]\n');
			for (key in names)
			{
				var value = values.get(key);
				var needsQuotes = value != StringTools.trim(value) || value.indexOf(";") >= 0 || value.indexOf("#") >= 0;
				buffer.add('$key = ${needsQuotes ? '"' + value + '"' : value}\n');
			}
		}
		return buffer.toString();
	}
}
