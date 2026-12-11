package lime.utils;

class Format
{
	static final UNITS:Array<String> = ["B", "KB", "MB", "GB", "TB", "PB"];

	public static function bytes(value:Float, decimals:Int = 1, binary:Bool = true):String
	{
		var base:Float = binary ? 1024 : 1000;
		var size:Float = Math.abs(value);
		var unit:Int = 0;
		while (size >= base && unit < UNITS.length - 1)
		{
			size /= base;
			unit++;
		}
		var text:String = unit == 0 ? Std.string(Math.round(size)) : fixed(size, decimals);
		return (value < 0 ? "-" : "") + text + " " + UNITS[unit];
	}

	public static function duration(milliseconds:Float, showMilliseconds:Bool = false):String
	{
		var negative:Bool = milliseconds < 0;
		var total:Float = Math.abs(milliseconds);
		var seconds:Int = Std.int(total / 1000);
		var hours:Int = Std.int(seconds / 3600);
		var minutes:Int = Std.int((seconds % 3600) / 60);
		var rest:Int = seconds % 60;
		var text:String = hours > 0 ? '$hours:${pad(minutes, 2)}:${pad(rest, 2)}' : '$minutes:${pad(rest, 2)}';
		if (showMilliseconds) text += "." + pad(Std.int(total % 1000), 3);
		return (negative ? "-" : "") + text;
	}

	public static function compactDuration(milliseconds:Float):String
	{
		var seconds:Float = Math.abs(milliseconds) / 1000;
		var sign:String = milliseconds < 0 ? "-" : "";
		if (seconds < 1) return sign + Math.round(Math.abs(milliseconds)) + "ms";
		if (seconds < 60) return sign + fixed(seconds, seconds < 10 ? 1 : 0) + "s";
		if (seconds < 3600) return sign + Std.int(seconds / 60) + "m " + Std.int(seconds % 60) + "s";
		if (seconds < 86400) return sign + Std.int(seconds / 3600) + "h " + Std.int((seconds % 3600) / 60) + "m";
		return sign + Std.int(seconds / 86400) + "d " + Std.int((seconds % 86400) / 3600) + "h";
	}

	public static function number(value:Float, decimals:Int = 0, thousands:String = ",", point:String = "."):String
	{
		var negative:Bool = value < 0;
		var text:String = fixed(Math.abs(value), decimals);
		var dot:Int = text.indexOf(".");
		var whole:String = dot >= 0 ? text.substr(0, dot) : text;
		var fraction:String = dot >= 0 ? text.substr(dot + 1) : "";
		var grouped:StringBuf = new StringBuf();
		for (i in 0...whole.length)
		{
			if (i > 0 && (whole.length - i) % 3 == 0) grouped.add(thousands);
			grouped.addChar(StringTools.fastCodeAt(whole, i));
		}
		return (negative ? "-" : "") + grouped.toString() + (fraction.length > 0 ? point + fraction : "");
	}

	public static function compact(value:Float, decimals:Int = 1):String
	{
		var size:Float = Math.abs(value);
		var suffixes:Array<String> = ["", "K", "M", "B", "T"];
		var index:Int = 0;
		while (size >= 1000 && index < suffixes.length - 1)
		{
			size /= 1000;
			index++;
		}
		var text:String = index == 0 ? Std.string(Math.round(size)) : fixed(size, decimals);
		if (text.indexOf(".") >= 0)
		{
			while (StringTools.endsWith(text, "0"))
				text = text.substr(0, text.length - 1);
			if (StringTools.endsWith(text, ".")) text = text.substr(0, text.length - 1);
		}
		return (value < 0 ? "-" : "") + text + suffixes[index];
	}

	public static function percent(value:Float, decimals:Int = 0):String
	{
		return fixed(value * 100, decimals) + "%";
	}

	public static function fixed(value:Float, decimals:Int):String
	{
		if (decimals <= 0) return Std.string(Math.round(value));
		var factor:Float = Math.pow(10, decimals);
		var rounded:Float = Math.round(value * factor);
		var negative:Bool = rounded < 0;
		var digits:String = Std.string(Math.abs(rounded));
		if (digits.indexOf("e") >= 0) return Std.string(value);
		while (digits.length <= decimals)
			digits = "0" + digits;
		var split:Int = digits.length - decimals;
		return (negative ? "-" : "") + digits.substr(0, split) + "." + digits.substr(split);
	}

	public static function pad(value:Int, length:Int):String
	{
		var text:String = Std.string(Std.int(Math.abs(value)));
		while (text.length < length)
			text = "0" + text;
		return (value < 0 ? "-" : "") + text;
	}
}
