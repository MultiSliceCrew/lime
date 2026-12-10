package lime.utils;

class Glob
{
	static var cache:Map<String, EReg> = new Map();

	public static function matches(pattern:String, path:String, ignoreCase:Bool = false):Bool
	{
		var normalized = StringTools.replace(path, "\\", "/");
		if (StringTools.startsWith(pattern, "!")) return !matches(pattern.substr(1), path, ignoreCase);
		return toRegex(pattern, ignoreCase).match(normalized);
	}

	public static function matchesAny(patterns:Array<String>, path:String, ignoreCase:Bool = false):Bool
	{
		var included = false;
		var hasInclude = false;
		for (pattern in patterns)
		{
			if (StringTools.startsWith(pattern, "!"))
			{
				if (included && matches(pattern.substr(1), path, ignoreCase)) included = false;
				continue;
			}
			hasInclude = true;
			if (!included && matches(pattern, path, ignoreCase)) included = true;
		}
		return hasInclude ? included : true;
	}

	public static function filter(patterns:Array<String>, paths:Array<String>, ignoreCase:Bool = false):Array<String>
	{
		return [for (path in paths) if (matchesAny(patterns, path, ignoreCase)) path];
	}

	public static function isPattern(text:String):Bool
	{
		for (char in ["*", "?", "[", "{"])
			if (text.indexOf(char) >= 0) return true;
		return false;
	}

	public static function toRegex(pattern:String, ignoreCase:Bool = false):EReg
	{
		var key = (ignoreCase ? "i:" : "s:") + pattern;
		var cached = cache.get(key);
		if (cached != null) return cached;
		var regex = new EReg("^" + translate(StringTools.replace(pattern, "\\", "/")) + "$", ignoreCase ? "i" : "");
		cache.set(key, regex);
		return regex;
	}

	static function translate(pattern:String):String
	{
		var out = new StringBuf();
		var i = 0;
		var braceDepth = 0;
		while (i < pattern.length)
		{
			var c = pattern.charAt(i);
			switch (c)
			{
				case "*":
					if (i + 1 < pattern.length && pattern.charAt(i + 1) == "*")
					{
						var slashAfter = i + 2 < pattern.length && pattern.charAt(i + 2) == "/";
						out.add(slashAfter ? "(?:.*/)?" : ".*");
						i += slashAfter ? 3 : 2;
						continue;
					}
					out.add("[^/]*");
				case "?":
					out.add("[^/]");
				case "[":
					var close = pattern.indexOf("]", i + 1);
					if (close < 0)
					{
						out.add("\\[");
					}
					else
					{
						var body = pattern.substring(i + 1, close);
						if (StringTools.startsWith(body, "!")) body = "^" + body.substr(1);
						out.add("[" + StringTools.replace(body, "\\", "\\\\") + "]");
						i = close + 1;
						continue;
					}
				case "{":
					braceDepth++;
					out.add("(?:");
				case "}":
					if (braceDepth > 0)
					{
						braceDepth--;
						out.add(")");
					}
					else
						out.add("\\}");
				case ",":
					out.add(braceDepth > 0 ? "|" : ",");
				case ".", "+", "(", ")", "^", "$", "|", "\\":
					out.add("\\" + c);
				default:
					out.add(c);
			}
			i++;
		}
		return out.toString();
	}
}
