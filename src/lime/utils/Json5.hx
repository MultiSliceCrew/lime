package lime.utils;

class Json5
{
	var text:String;
	var position:Int = 0;
	var line:Int = 1;

	function new(text:String)
	{
		this.text = text;
	}

	public static function parse(text:String):Dynamic
	{
		var parser:Json5 = new Json5(text);
		if (parser.text.length > 0 && StringTools.fastCodeAt(parser.text, 0) == 0xFEFF) parser.position = 1;
		parser.skip();
		var value:Dynamic = parser.value();
		parser.skip();
		if (parser.position < parser.text.length) parser.fail("Unexpected text after the value");
		return value;
	}

	public static function tryParse(text:String, ?fallback:Dynamic):Dynamic
	{
		try
		{
			return parse(text);
		}
		catch (e:Dynamic)
		{
			return fallback;
		}
	}

	function fail(message:String):Dynamic
	{
		throw '$message at line $line';
	}

	inline function peek():Int
	{
		return position < text.length ? StringTools.fastCodeAt(text, position) : -1;
	}

	function next():Int
	{
		var c:Int = peek();
		position++;
		if (c == "\n".code) line++;
		return c;
	}

	function skip():Void
	{
		while (position < text.length)
		{
			var c:Int = peek();
			if (c == " ".code || c == "\t".code || c == "\n".code || c == "\r".code || c == 0xA0 || c == 0xFEFF)
			{
				next();
				continue;
			}
			if (c == "/".code && position + 1 < text.length)
			{
				var after:Int = StringTools.fastCodeAt(text, position + 1);
				if (after == "/".code)
				{
					while (position < text.length && peek() != "\n".code)
						next();
					continue;
				}
				if (after == "*".code)
				{
					next();
					next();
					while (position < text.length && !(peek() == "*".code && position + 1 < text.length && StringTools.fastCodeAt(text, position + 1) == "/".code))
						next();
					if (position >= text.length) fail("Unclosed comment");
					next();
					next();
					continue;
				}
			}
			if (c == "#".code)
			{
				while (position < text.length && peek() != "\n".code)
					next();
				continue;
			}
			break;
		}
	}

	function value():Dynamic
	{
		var c:Int = peek();
		return switch (c)
		{
			case "{".code: object();
			case "[".code: array();
			case "\"".code, "'".code: string();
			case -1: fail("Unexpected end");
			default:
				if (c == "-".code || c == "+".code || c == ".".code || (c >= "0".code && c <= "9".code)) number();
				else
					word();
		}
	}

	function object():Dynamic
	{
		next();
		var result:Dynamic = {};
		skip();
		while (peek() != "}".code)
		{
			if (peek() == -1) fail("Unclosed object");
			var key:String = peek() == "\"".code || peek() == "'".code ? string() : identifier();
			skip();
			if (next() != ":".code) fail('Expected ":" after "$key"');
			skip();
			Reflect.setField(result, key, value());
			skip();
			if (peek() == ",".code)
			{
				next();
				skip();
			}
			else if (peek() != "}".code) fail("Expected \",\" or \"}\"");
		}
		next();
		return result;
	}

	function array():Array<Dynamic>
	{
		next();
		var result:Array<Dynamic> = [];
		skip();
		while (peek() != "]".code)
		{
			if (peek() == -1) fail("Unclosed array");
			result.push(value());
			skip();
			if (peek() == ",".code)
			{
				next();
				skip();
			}
			else if (peek() != "]".code) fail("Expected \",\" or \"]\"");
		}
		next();
		return result;
	}

	function string():String
	{
		var quote:Int = next();
		var buffer:StringBuf = new StringBuf();
		while (true)
		{
			var c:Int = next();
			if (c == -1) fail("Unclosed string");
			if (c == quote) break;
			if (c == "\\".code)
			{
				var escape:Int = next();
				switch (escape)
				{
					case "n".code: buffer.addChar("\n".code);
					case "r".code: buffer.addChar("\r".code);
					case "t".code: buffer.addChar("\t".code);
					case "b".code: buffer.addChar(8);
					case "f".code: buffer.addChar(12);
					case "0".code: buffer.addChar(0);
					case "\n".code:
					case "\r".code:
						if (peek() == "\n".code) next();
					case "u".code:
						var hex:String = text.substr(position, 4);
						var code:Null<Int> = Std.parseInt("0x" + hex);
						if (code == null || hex.length < 4) fail("Bad unicode escape");
						position += 4;
						if (code >= 0xD800 && code <= 0xDBFF && text.substr(position, 2) == "\\u")
						{
							var low:Null<Int> = Std.parseInt("0x" + text.substr(position + 2, 4));
							if (low != null && low >= 0xDC00 && low <= 0xDFFF)
							{
								position += 6;
								code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00);
							}
						}
						buffer.addChar(code);
					default:
						buffer.addChar(escape);
				}
			}
			else
				buffer.addChar(c);
		}
		return buffer.toString();
	}

	function identifier():String
	{
		var start:Int = position;
		while (position < text.length)
		{
			var c:Int = peek();
			if (c == "_".code || c == "$".code || c == "-".code || (c >= "a".code && c <= "z".code) || (c >= "A".code && c <= "Z".code)
				|| (c >= "0".code && c <= "9".code) || c > 127) next();
			else
				break;
		}
		if (position == start) fail("Expected a key");
		return text.substring(start, position);
	}

	function number():Float
	{
		var start:Int = position;
		var sign:Float = 1;
		if (peek() == "+".code) next();
		else if (peek() == "-".code)
		{
			sign = -1;
			next();
		}
		var rest:String = text.substr(position, 8);
		if (StringTools.startsWith(rest, "Infinity"))
		{
			position += 8;
			return sign * Math.POSITIVE_INFINITY;
		}
		if (StringTools.startsWith(rest, "NaN"))
		{
			position += 3;
			return Math.NaN;
		}
		if (peek() == "0".code && position + 1 < text.length && (StringTools.fastCodeAt(text, position + 1) | 32) == "x".code)
		{
			position += 2;
			var hexStart:Int = position;
			while (position < text.length && isHex(peek()))
				position++;
			return sign * Std.parseFloat(Std.string(Std.parseInt("0x" + text.substring(hexStart, position))));
		}
		while (position < text.length)
		{
			var c:Int = peek();
			if ((c >= "0".code && c <= "9".code) || c == ".".code || c == "e".code || c == "E".code
				|| ((c == "+".code || c == "-".code) && position > start && (StringTools.fastCodeAt(text, position - 1) | 32) == "e".code)) position++;
			else
				break;
		}
		var literal:String = text.substring(start, position);
		var parsed:Float = Std.parseFloat(StringTools.replace(literal, "+", ""));
		if (Math.isNaN(parsed)) fail('Bad number "$literal"');
		return parsed;
	}

	static inline function isHex(c:Int):Bool
	{
		return (c >= "0".code && c <= "9".code) || (c >= "a".code && c <= "f".code) || (c >= "A".code && c <= "F".code);
	}

	function word():Dynamic
	{
		var rest:String = text.substr(position, 9);
		if (StringTools.startsWith(rest, "true"))
		{
			position += 4;
			return true;
		}
		if (StringTools.startsWith(rest, "false"))
		{
			position += 5;
			return false;
		}
		if (StringTools.startsWith(rest, "null"))
		{
			position += 4;
			return null;
		}
		if (StringTools.startsWith(rest, "Infinity"))
		{
			position += 8;
			return Math.POSITIVE_INFINITY;
		}
		if (StringTools.startsWith(rest, "NaN"))
		{
			position += 3;
			return Math.NaN;
		}
		return fail("Unexpected character \"" + String.fromCharCode(peek()) + "\"");
	}
}
