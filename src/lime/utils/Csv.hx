package lime.utils;

class Csv
{
	public static function parse(text:String, separator:String = ",", trimCells:Bool = false):Array<Array<String>>
	{
		var rows:Array<Array<String>> = [];
		if (text == null || text.length == 0) return rows;
		if (StringTools.fastCodeAt(text, 0) == 0xFEFF) text = text.substr(1);
		var sep = StringTools.fastCodeAt(separator, 0);
		var row:Array<String> = [];
		var cell = new StringBuf();
		var quoted = false;
		var wasQuoted = false;
		var i = 0;
		var length = text.length;
		inline function endCell()
		{
			var value = cell.toString();
			row.push(trimCells && !wasQuoted ? StringTools.trim(value) : value);
			cell = new StringBuf();
			wasQuoted = false;
		}
		while (i < length)
		{
			var c = StringTools.fastCodeAt(text, i);
			if (quoted)
			{
				if (c == '"'.code)
				{
					if (i + 1 < length && StringTools.fastCodeAt(text, i + 1) == '"'.code)
					{
						cell.addChar('"'.code);
						i++;
					}
					else quoted = false;
				}
				else cell.addChar(c);
			}
			else if (c == '"'.code && StringTools.trim(cell.toString()).length == 0)
			{
				cell = new StringBuf();
				quoted = true;
				wasQuoted = true;
			}
			else if (c == sep) endCell();
			else if (c == '\n'.code || c == '\r'.code)
			{
				endCell();
				rows.push(row);
				row = [];
				if (c == '\r'.code && i + 1 < length && StringTools.fastCodeAt(text, i + 1) == '\n'.code) i++;
			}
			else cell.addChar(c);
			i++;
		}
		var last = cell.toString();
		if (last.length > 0 || row.length > 0 || wasQuoted)
		{
			endCell();
			rows.push(row);
		}
		return rows;
	}

	public static function parseObjects(text:String, separator:String = ",", trimCells:Bool = true):Array<Map<String, String>>
	{
		var rows = parse(text, separator, trimCells);
		if (rows.length == 0) return [];
		var header = rows[0];
		var result:Array<Map<String, String>> = [];
		for (r in 1...rows.length)
		{
			var row = rows[r];
			if (row.length == 1 && row[0].length == 0) continue;
			var entry = new Map<String, String>();
			for (c in 0...header.length)
				entry.set(header[c], c < row.length ? row[c] : "");
			result.push(entry);
		}
		return result;
	}

	public static function escape(value:Null<String>, separator:String = ","):String
	{
		if (value == null) return "";
		if (value.indexOf(separator) < 0 && value.indexOf('"') < 0 && value.indexOf("\n") < 0 && value.indexOf("\r") < 0
			&& StringTools.trim(value) == value) return value;
		return '"' + StringTools.replace(value, '"', '""') + '"';
	}

	public static function stringify(rows:Array<Array<String>>, separator:String = ",", newline:String = "\n"):String
	{
		var buffer = new StringBuf();
		for (r in 0...rows.length)
		{
			if (r > 0) buffer.add(newline);
			var row = rows[r];
			for (c in 0...row.length)
			{
				if (c > 0) buffer.add(separator);
				buffer.add(escape(row[c], separator));
			}
		}
		return buffer.toString();
	}
}
