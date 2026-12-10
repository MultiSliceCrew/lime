package lime.utils;

typedef FuzzyMatch<T> =
{
	var item:T;
	var score:Float;
	var positions:Array<Int>;
}

class Fuzzy
{
	public static function score(query:String, text:String, ?positions:Array<Int>):Float
	{
		if (query == null || query.length == 0) return 1;
		if (text == null || text.length == 0) return 0;
		var q = query.toLowerCase();
		var t = text.toLowerCase();
		var direct = t.indexOf(q);
		if (direct >= 0)
		{
			if (positions != null)
				for (i in 0...q.length)
					positions.push(direct + i);
			var bonus = direct == 0 ? 0.25 : (isBoundary(text, direct) ? 0.15 : 0);
			return Math.min(1, 0.7 + bonus + 0.05 * (q.length / t.length));
		}
		var total = 0.0;
		var previous = -2;
		var ti = 0;
		var found:Array<Int> = [];
		for (qi in 0...q.length)
		{
			var c = q.charAt(qi);
			if (c == " ") continue;
			var at = t.indexOf(c, ti);
			if (at < 0) return 0;
			var points = 1.0;
			if (at == previous + 1) points += 1.5;
			if (isBoundary(text, at)) points += 1.0;
			if (at == 0) points += 0.5;
			points -= Math.min(1.0, (at - ti) * 0.05);
			total += points;
			found.push(at);
			previous = at;
			ti = at + 1;
		}
		if (positions != null)
			for (p in found)
				positions.push(p);
		var best = q.length * 4.0;
		return Math.max(0.01, Math.min(0.69, total / best * 0.69));
	}

	public static function search<T>(query:String, items:Array<T>, toText:T->String, limit:Int = -1, minScore:Float = 0.01):Array<FuzzyMatch<T>>
	{
		var results:Array<FuzzyMatch<T>> = [];
		for (item in items)
		{
			var positions:Array<Int> = [];
			var value = score(query, toText(item), positions);
			if (value >= minScore) results.push({item: item, score: value, positions: positions});
		}
		results.sort((a, b) -> a.score > b.score ? -1 : (a.score < b.score ? 1 : 0));
		return limit > 0 && results.length > limit ? results.slice(0, limit) : results;
	}

	public static function distance(a:String, b:String):Int
	{
		if (a == b) return 0;
		if (a.length == 0) return b.length;
		if (b.length == 0) return a.length;
		var previous = [for (i in 0...b.length + 1) i];
		var current = [for (_ in 0...b.length + 1) 0];
		for (i in 1...a.length + 1)
		{
			current[0] = i;
			for (j in 1...b.length + 1)
			{
				var cost = a.charCodeAt(i - 1) == b.charCodeAt(j - 1) ? 0 : 1;
				var value = previous[j] + 1;
				if (current[j - 1] + 1 < value) value = current[j - 1] + 1;
				if (previous[j - 1] + cost < value) value = previous[j - 1] + cost;
				current[j] = value;
			}
			var swap = previous;
			previous = current;
			current = swap;
		}
		return previous[b.length];
	}

	public static function closest(word:String, options:Array<String>, maxDistance:Int = 3):Null<String>
	{
		var best:Null<String> = null;
		var bestDistance = maxDistance + 1;
		var lower = word.toLowerCase();
		for (option in options)
		{
			var d = distance(lower, option.toLowerCase());
			if (d < bestDistance)
			{
				bestDistance = d;
				best = option;
			}
		}
		return best;
	}

	static function isBoundary(text:String, index:Int):Bool
	{
		if (index <= 0) return true;
		var before = text.charCodeAt(index - 1);
		var current = text.charCodeAt(index);
		if (before == " ".code || before == "-".code || before == "_".code || before == "/".code || before == ".".code) return true;
		return before >= "a".code && before <= "z".code && current >= "A".code && current <= "Z".code;
	}
}
