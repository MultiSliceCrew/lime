package lime.utils;

enum abstract DiffOp(Int)
{
	var EQUAL = 0;
	var INSERT = 1;
	var DELETE = 2;
}

typedef DiffLine =
{
	var op:DiffOp;
	var text:String;
	var oldLine:Int;
	var newLine:Int;
}

class TextDiff
{
	public static function lines(oldText:String, newText:String):Array<DiffLine>
	{
		return compare(split(oldText), split(newText));
	}

	public static function compare(a:Array<String>, b:Array<String>):Array<DiffLine>
	{
		var start = 0;
		while (start < a.length && start < b.length && a[start] == b[start])
			start++;
		var endA = a.length;
		var endB = b.length;
		while (endA > start && endB > start && a[endA - 1] == b[endB - 1])
		{
			endA--;
			endB--;
		}
		var result:Array<DiffLine> = [];
		for (i in 0...start)
			result.push({op: EQUAL, text: a[i], oldLine: i, newLine: i});
		var middle = myers(a, start, endA, b, start, endB);
		for (line in middle)
			result.push(line);
		for (i in 0...(a.length - endA))
			result.push({op: EQUAL, text: a[endA + i], oldLine: endA + i, newLine: endB + i});
		return result;
	}

	static function myers(a:Array<String>, aStart:Int, aEnd:Int, b:Array<String>, bStart:Int, bEnd:Int):Array<DiffLine>
	{
		var n = aEnd - aStart;
		var m = bEnd - bStart;
		var result:Array<DiffLine> = [];
		if (n == 0)
		{
			for (j in 0...m)
				result.push({op: INSERT, text: b[bStart + j], oldLine: -1, newLine: bStart + j});
			return result;
		}
		if (m == 0)
		{
			for (i in 0...n)
				result.push({op: DELETE, text: a[aStart + i], oldLine: aStart + i, newLine: -1});
			return result;
		}
		var max = n + m;
		var offset = max + 1;
		var v:Array<Int> = [for (_ in 0...(2 * max + 3)) 0];
		var trace:Array<Array<Int>> = [];
		var found = false;
		var d = 0;
		while (d <= max && !found)
		{
			trace.push(v.copy());
			var k = -d;
			while (k <= d)
			{
				var x:Int;
				if (k == -d || (k != d && v[offset + k - 1] < v[offset + k + 1]))
					x = v[offset + k + 1];
				else
					x = v[offset + k - 1] + 1;
				var y = x - k;
				while (x < n && y < m && a[aStart + x] == b[bStart + y])
				{
					x++;
					y++;
				}
				v[offset + k] = x;
				if (x >= n && y >= m)
				{
					found = true;
					break;
				}
				k += 2;
			}
			if (!found) d++;
		}
		var x = n;
		var y = m;
		var reversed:Array<DiffLine> = [];
		var step = d;
		while (step > 0)
		{
			var previous = trace[step];
			var k = x - y;
			var prevK:Int;
			if (k == -step || (k != step && previous[offset + k - 1] < previous[offset + k + 1]))
				prevK = k + 1;
			else
				prevK = k - 1;
			var prevX = previous[offset + prevK];
			var prevY = prevX - prevK;
			while (x > prevX && y > prevY)
			{
				x--;
				y--;
				reversed.push({op: EQUAL, text: a[aStart + x], oldLine: aStart + x, newLine: bStart + y});
			}
			if (x == prevX)
			{
				y--;
				reversed.push({op: INSERT, text: b[bStart + y], oldLine: -1, newLine: bStart + y});
			}
			else
			{
				x--;
				reversed.push({op: DELETE, text: a[aStart + x], oldLine: aStart + x, newLine: -1});
			}
			step--;
		}
		while (x > 0 && y > 0)
		{
			x--;
			y--;
			reversed.push({op: EQUAL, text: a[aStart + x], oldLine: aStart + x, newLine: bStart + y});
		}
		reversed.reverse();
		return reversed;
	}

	public static function unified(oldText:String, newText:String, context:Int = 3, oldName:String = "a", newName:String = "b"):String
	{
		var diff = lines(oldText, newText);
		var changes = [for (i in 0...diff.length) if (diff[i].op != EQUAL) i];
		if (changes.length == 0) return "";
		var out = new StringBuf();
		out.add('--- $oldName\n+++ $newName\n');
		var index = 0;
		while (index < changes.length)
		{
			var first = changes[index];
			var last = first;
			while (index + 1 < changes.length && changes[index + 1] - last <= context * 2 + 1)
			{
				index++;
				last = changes[index];
			}
			var from = Std.int(Math.max(0, first - context));
			var to = Std.int(Math.min(diff.length - 1, last + context));
			var oldStart = -1;
			var newStart = -1;
			var oldCount = 0;
			var newCount = 0;
			for (i in from...to + 1)
			{
				var line = diff[i];
				if (line.op != INSERT)
				{
					if (oldStart < 0) oldStart = line.oldLine;
					oldCount++;
				}
				if (line.op != DELETE)
				{
					if (newStart < 0) newStart = line.newLine;
					newCount++;
				}
			}
			out.add('@@ -${oldStart + 1},$oldCount +${newStart + 1},$newCount @@\n');
			for (i in from...to + 1)
			{
				var line = diff[i];
				out.add(switch (line.op)
				{
					case INSERT: "+";
					case DELETE: "-";
					default: " ";
				});
				out.add(line.text);
				out.add("\n");
			}
			index++;
		}
		return out.toString();
	}

	public static function similarity(oldText:String, newText:String):Float
	{
		var diff = lines(oldText, newText);
		if (diff.length == 0) return 1;
		var same = 0;
		for (line in diff)
			if (line.op == EQUAL) same++;
		return same * 2 / (diff.length + same);
	}

	public static function stats(oldText:String, newText:String):{added:Int, removed:Int, unchanged:Int}
	{
		var result = {added: 0, removed: 0, unchanged: 0};
		for (line in lines(oldText, newText))
			switch (line.op)
			{
				case INSERT: result.added++;
				case DELETE: result.removed++;
				default: result.unchanged++;
			}
		return result;
	}

	static function split(text:String):Array<String>
	{
		if (text == null || text == "") return [];
		var normalized = StringTools.replace(text, "\r\n", "\n");
		var parts = normalized.split("\n");
		if (parts.length > 0 && parts[parts.length - 1] == "") parts.pop();
		return parts;
	}
}
