package lime._internal.net;

@:noCompletion class HTTPAddress
{
	public var secure(default, null):Bool;
	public var host(default, null):String;
	public var port(default, null):Int;
	public var path(default, null):String;
	public var user(default, null):Null<String>;

	public var origin(get, never):String;
	public var authority(get, never):String;

	private function new() {}

	public static function parse(url:String):HTTPAddress
	{
		final expression = ~/^(https?):\/\/([^\/?#]*)([^#]*)/i;
		if (!expression.match(StringTools.trim(url))) throw "Invalid URL: " + url;

		final result = new HTTPAddress();
		result.secure = expression.matched(1).toLowerCase() == "https";

		var authority:String = expression.matched(2);
		final at:Int = authority.lastIndexOf("@");
		if (at >= 0)
		{
			result.user = StringTools.urlDecode(authority.substr(0, at));
			authority = authority.substr(at + 1);
		}

		final bracket:Int = authority.lastIndexOf("]");
		final colon:Int = authority.indexOf(":", bracket < 0 ? 0 : bracket);
		var port:Null<Int> = null;
		if (colon >= 0)
		{
			port = Std.parseInt(authority.substr(colon + 1));
			authority = authority.substr(0, colon);
		}

		if (authority.length == 0) throw "Invalid URL: " + url;
		result.host = authority.toLowerCase();
		result.port = port == null ? (result.secure ? 443 : 80) : port;

		final path:String = encode(expression.matched(3));
		result.path = path.length == 0 ? "/" : (path.charAt(0) == "?" ? "/" + path : path);
		return result;
	}

	public static function resolve(base:String, location:String):String
	{
		location = StringTools.trim(location);
		if (~/^[a-z][a-z0-9+.-]*:/i.match(location)) return location;

		final address:HTTPAddress = parse(base);
		final root:String = (address.secure ? "https://" : "http://") + address.authority;
		if (StringTools.startsWith(location, "//")) return (address.secure ? "https:" : "http:") + location;
		if (StringTools.startsWith(location, "/")) return root + location;

		var path:String = address.path;
		final query:Int = path.indexOf("?");
		if (query >= 0) path = path.substr(0, query);
		if (location.length == 0) return root + address.path;
		if (StringTools.startsWith(location, "?")) return root + path + location;

		final parts:Array<String> = path.substr(0, path.lastIndexOf("/")).split("/");
		final rest:Int = location.indexOf("?");
		final target:Array<String> = (rest < 0 ? location : location.substr(0, rest)).split("/");
		for (index => part in target)
		{
			if (part == ".." && parts.length > 1) parts.pop();
			else if (part != "." && part != "..") parts.push(part);
			if (index == target.length - 1 && (part == "." || part == "..")) parts.push("");
		}
		return root + parts.join("/") + (rest < 0 ? "" : location.substr(rest));
	}

	private static function encode(path:String):String
	{
		var plain:Bool = true;
		for (index in 0...path.length)
		{
			final code:Int = StringTools.fastCodeAt(path, index);
			if (code <= 32 || code >= 127) plain = false;
		}
		if (plain) return path;

		final result = new StringBuf();
		final bytes = haxe.io.Bytes.ofString(path);
		for (index in 0...bytes.length)
		{
			final code:Int = bytes.get(index);
			if (code <= 32 || code >= 127) result.add("%" + StringTools.hex(code, 2));
			else
				result.addChar(code);
		}
		return result.toString();
	}

	private function get_origin():String
	{
		return (secure ? "https://" : "http://") + host + ":" + port;
	}

	private function get_authority():String
	{
		return port == (secure ? 443 : 80) ? host : host + ":" + port;
	}
}
