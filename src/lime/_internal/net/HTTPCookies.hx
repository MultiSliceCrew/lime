package lime._internal.net;

#if target.threaded
import sys.thread.Mutex;
#end

private typedef Cookie =
{
	var name:String;
	var value:String;
	var domain:String;
	var exact:Bool;
	var path:String;
	var secure:Bool;
	var expires:Float;
}

@:noCompletion class HTTPCookies
{
	private static inline var LIMIT:Int = 1000;

	private static final MONTHS:Array<String> = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

	private static var cookies:Array<Cookie> = [];
	#if target.threaded
	private static final mutex:Mutex = new Mutex();
	#end

	public static function clear():Void
	{
		lock();
		cookies = [];
		unlock();
	}

	public static function store(address:HTTPAddress, header:String):Void
	{
		final parts:Array<String> = header.split(";");
		final pair:String = StringTools.trim(parts.shift());
		final equals:Int = pair.indexOf("=");
		if (equals <= 0) return;

		final cookie:Cookie = {
			name: StringTools.trim(pair.substr(0, equals)),
			value: StringTools.trim(pair.substr(equals + 1)),
			domain: address.host,
			exact: true,
			path: defaultPath(address.path),
			secure: false,
			expires: Math.POSITIVE_INFINITY
		};

		var maxAge:Null<Float> = null;
		for (part in parts)
		{
			final split:Int = part.indexOf("=");
			final key:String = StringTools.trim(split < 0 ? part : part.substr(0, split)).toLowerCase();
			final value:String = split < 0 ? "" : StringTools.trim(part.substr(split + 1));
			switch (key)
			{
				case "domain":
					var domain:String = value.toLowerCase();
					if (StringTools.startsWith(domain, ".")) domain = domain.substr(1);
					if (domain.length == 0) continue;
					if (!covers(domain, address.host) || (domain != address.host && domain.indexOf(".") < 0)) return;
					cookie.domain = domain;
					cookie.exact = false;
				case "path":
					if (StringTools.startsWith(value, "/")) cookie.path = value;
				case "secure":
					cookie.secure = true;
				case "max-age":
					final seconds:Float = Std.parseFloat(value);
					if (!Math.isNaN(seconds)) maxAge = seconds;
				case "expires":
					final time:Float = parseDate(value);
					if (!Math.isNaN(time)) cookie.expires = time;
				default:
			}
		}

		final now:Float = Date.now().getTime();
		if (maxAge != null) cookie.expires = now + maxAge * 1000;

		lock();
		cookies = cookies.filter(other -> other.expires > now
			&& !(other.name == cookie.name && other.domain == cookie.domain && other.path == cookie.path));
		if (cookie.expires > now) cookies.push(cookie);
		if (cookies.length > LIMIT) cookies.shift();
		unlock();
	}

	public static function header(address:HTTPAddress):Null<String>
	{
		final now:Float = Date.now().getTime();
		var path:String = address.path;
		final query:Int = path.indexOf("?");
		if (query >= 0) path = path.substr(0, query);

		lock();
		final found:Array<Cookie> = cookies.filter(cookie -> cookie.expires > now
			&& (!cookie.secure || address.secure)
			&& (cookie.exact ? cookie.domain == address.host : covers(cookie.domain, address.host))
			&& isUnder(path, cookie.path));
		unlock();

		if (found.length == 0) return null;
		found.sort((a, b) -> b.path.length - a.path.length);
		return [for (cookie in found) cookie.name + "=" + cookie.value].join("; ");
	}

	private static function covers(domain:String, host:String):Bool
	{
		return host == domain || (StringTools.endsWith(host, "." + domain) && !~/^[0-9.]+$/.match(host));
	}

	private static function isUnder(path:String, folder:String):Bool
	{
		return path == folder
			|| (StringTools.startsWith(path, folder) && (StringTools.endsWith(folder, "/") || path.charAt(folder.length) == "/"));
	}

	private static function defaultPath(path:String):String
	{
		final query:Int = path.indexOf("?");
		final plain:String = query < 0 ? path : path.substr(0, query);
		final slash:Int = plain.lastIndexOf("/");
		return slash <= 0 ? "/" : plain.substr(0, slash);
	}

	private static function parseDate(value:String):Float
	{
		final expression = ~/(\d{1,2})[ -]([a-z]{3})[a-z]*[ -](\d{2,4}) (\d{1,2}):(\d{2}):(\d{2})/i;
		if (!expression.match(value)) return Math.NaN;

		final month:Int = MONTHS.indexOf(expression.matched(2).toLowerCase());
		if (month < 0) return Math.NaN;

		var year:Int = number(expression.matched(3));
		if (year < 100) year += year < 70 ? 2000 : 1900;

		final shifted:Int = month < 2 ? year - 1 : year;
		final era:Int = Math.floor(shifted / 400);
		final yearOfEra:Int = shifted - era * 400;
		final dayOfYear:Int = Std.int((153 * (month + (month > 1 ? -2 : 10)) + 2) / 5) + number(expression.matched(1)) - 1;
		final dayOfEra:Int = yearOfEra * 365 + Std.int(yearOfEra / 4) - Std.int(yearOfEra / 100) + dayOfYear;
		final days:Float = era * 146097.0 + dayOfEra - 719468;
		return (days * 86400 + number(expression.matched(4)) * 3600 + number(expression.matched(5)) * 60 + number(expression.matched(6))) * 1000;
	}

	private static inline function number(text:String):Int
	{
		final value:Null<Int> = Std.parseInt(~/^0+(?=\d)/.replace(text, ""));
		return value == null ? 0 : value;
	}

	private static inline function lock():Void
	{
		#if target.threaded
		mutex.acquire();
		#end
	}

	private static inline function unlock():Void
	{
		#if target.threaded
		mutex.release();
		#end
	}
}
