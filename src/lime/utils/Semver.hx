package lime.utils;

class Semver
{
	public var major(default, null):Int;
	public var minor(default, null):Int;
	public var patch(default, null):Int;
	public var prerelease(default, null):Array<String>;
	public var build(default, null):Array<String>;

	static final PATTERN = ~/^v?(\d+)(?:\.(\d+))?(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+([0-9A-Za-z.-]+))?$/;

	public function new(major:Int = 0, minor:Int = 0, patch:Int = 0, ?prerelease:Array<String>, ?build:Array<String>)
	{
		this.major = major;
		this.minor = minor;
		this.patch = patch;
		this.prerelease = prerelease != null ? prerelease : [];
		this.build = build != null ? build : [];
	}

	public static function parse(text:String):Null<Semver>
	{
		if (text == null) return null;
		var value = StringTools.trim(text);
		if (value.charAt(0) == "=") value = StringTools.trim(value.substr(1));
		if (!PATTERN.match(value)) return null;
		return new Semver(Std.parseInt(PATTERN.matched(1)), number(PATTERN.matched(2)), number(PATTERN.matched(3)), parts(PATTERN.matched(4)),
			parts(PATTERN.matched(5)));
	}

	public static function isValid(text:String):Bool
	{
		return parse(text) != null;
	}

	public static function compareStrings(a:String, b:String):Int
	{
		var left = parse(a);
		var right = parse(b);
		if (left == null || right == null) return left == null ? (right == null ? 0 : -1) : 1;
		return left.compare(right);
	}

	public static function sort(versions:Array<String>, descending:Bool = false):Array<String>
	{
		var result = versions.copy();
		result.sort((a, b) -> descending ? compareStrings(b, a) : compareStrings(a, b));
		return result;
	}

	public static function maxSatisfying(versions:Array<String>, range:String):Null<String>
	{
		var best:Null<String> = null;
		for (version in versions)
		{
			if (satisfies(version, range) && (best == null || compareStrings(version, best) > 0)) best = version;
		}
		return best;
	}

	public function compare(other:Semver):Int
	{
		if (major != other.major) return major < other.major ? -1 : 1;
		if (minor != other.minor) return minor < other.minor ? -1 : 1;
		if (patch != other.patch) return patch < other.patch ? -1 : 1;
		if (prerelease.length == 0 || other.prerelease.length == 0)
		{
			if (prerelease.length == other.prerelease.length) return 0;
			return prerelease.length == 0 ? 1 : -1;
		}
		var count = prerelease.length < other.prerelease.length ? prerelease.length : other.prerelease.length;
		for (i in 0...count)
		{
			var result = compareIdentifier(prerelease[i], other.prerelease[i]);
			if (result != 0) return result;
		}
		return prerelease.length == other.prerelease.length ? 0 : (prerelease.length < other.prerelease.length ? -1 : 1);
	}

	public inline function equals(other:Semver):Bool
	{
		return compare(other) == 0;
	}

	public function bump(part:String = "patch", ?prereleaseTag:String):Semver
	{
		return switch (part)
		{
			case "major": new Semver(major + 1, 0, 0);
			case "minor": new Semver(major, minor + 1, 0);
			case "prerelease":
				var tags = prerelease.copy();
				if (tags.length == 0)
					return new Semver(major, minor, patch + 1, [prereleaseTag != null ? prereleaseTag : "beta", "0"]);
				var last = Std.parseInt(tags[tags.length - 1]);
				if (last != null) tags[tags.length - 1] = Std.string(last + 1);
				else tags.push("0");
				new Semver(major, minor, patch, tags);
			default: prerelease.length > 0 ? new Semver(major, minor, patch) : new Semver(major, minor, patch + 1);
		}
	}

	public var isPrerelease(get, never):Bool;

	function get_isPrerelease():Bool
	{
		return prerelease.length > 0;
	}

	public function toString():String
	{
		var text = '$major.$minor.$patch';
		if (prerelease.length > 0) text += "-" + prerelease.join(".");
		if (build.length > 0) text += "+" + build.join(".");
		return text;
	}

	public static function satisfies(version:String, range:String):Bool
	{
		var parsed = parse(version);
		if (parsed == null) return false;
		if (range == null || StringTools.trim(range) == "" || StringTools.trim(range) == "*") return parsed.prerelease.length == 0;
		for (alternative in range.split("||"))
		{
			if (matchesSet(parsed, StringTools.trim(alternative))) return true;
		}
		return false;
	}

	static function matchesSet(version:Semver, set:String):Bool
	{
		var hyphen = ~/^\s*(\S+)\s+-\s+(\S+)\s*$/;
		if (hyphen.match(set)) set = ">=" + hyphen.matched(1) + " <=" + hyphen.matched(2);
		var comparators:Array<{op:String, version:Semver}> = [];
		for (token in ~/\s+/g.split(set))
		{
			if (token.length == 0) continue;
			if (!expand(token, comparators)) return false;
		}
		var allowPre = false;
		for (item in comparators)
		{
			if (!test(version, item.op, item.version)) return false;
			if (item.version.prerelease.length > 0 && item.version.major == version.major && item.version.minor == version.minor
				&& item.version.patch == version.patch) allowPre = true;
		}
		return version.prerelease.length == 0 || allowPre;
	}

	static function expand(token:String, out:Array<{op:String, version:Semver}>):Bool
	{
		var op = "";
		var operators = [">=", "<=", ">", "<", "=", "^", "~"];
		for (candidate in operators)
		{
			if (StringTools.startsWith(token, candidate))
			{
				op = candidate;
				token = token.substr(candidate.length);
				break;
			}
		}
		if (StringTools.startsWith(token, "v")) token = token.substr(1);
		var pieces = token.split("-")[0].split("+")[0].split(".");
		var wild = function(index:Int) return index >= pieces.length || pieces[index] == "x" || pieces[index] == "X" || pieces[index] == "*";
		if (wild(0))
		{
			if (op == "<" || op == ">") out.push({op: "<", version: new Semver(0, 0, 0, ["0"])});
			return true;
		}
		var major = Std.parseInt(pieces[0]);
		if (major == null) return false;
		if (wild(1) || wild(2))
		{
			var minor = wild(1) ? 0 : Std.parseInt(pieces[1]);
			if (minor == null) return false;
			var lower = new Semver(major, minor, 0);
			var upper = wild(1) ? new Semver(major + 1, 0, 0, ["0"]) : new Semver(major, minor + 1, 0, ["0"]);
			switch (op)
			{
				case ">": out.push({op: ">=", version: wild(1) ? new Semver(major + 1, 0, 0) : new Semver(major, minor + 1, 0)});
				case "<": out.push({op: "<", version: lower});
				case ">=": out.push({op: ">=", version: lower});
				case "<=": out.push({op: "<", version: upper});
				case "^" if (!wild(1) && major == 0):
					out.push({op: ">=", version: lower});
					out.push({op: "<", version: new Semver(0, minor + 1, 0, ["0"])});
				default:
					out.push({op: ">=", version: lower});
					out.push({op: "<", version: upper});
			}
			return true;
		}
		var exact = parse(token);
		if (exact == null) return false;
		switch (op)
		{
			case "^":
				out.push({op: ">=", version: exact});
				var upper = exact.major > 0 ? new Semver(exact.major + 1, 0, 0, ["0"]) : exact.minor > 0 ? new Semver(0, exact.minor + 1, 0,
					["0"]) : new Semver(0, 0, exact.patch + 1, ["0"]);
				out.push({op: "<", version: upper});
			case "~":
				out.push({op: ">=", version: exact});
				out.push({op: "<", version: new Semver(exact.major, exact.minor + 1, 0, ["0"])});
			case "":
				out.push({op: "=", version: exact});
			default:
				out.push({op: op, version: exact});
		}
		return true;
	}

	static function test(version:Semver, op:String, target:Semver):Bool
	{
		var result = version.compare(target);
		return switch (op)
		{
			case ">": result > 0;
			case ">=": result >= 0;
			case "<": result < 0;
			case "<=": result <= 0;
			default: result == 0;
		}
	}

	static function compareIdentifier(a:String, b:String):Int
	{
		var na = isNumber(a) ? Std.parseInt(a) : null;
		var nb = isNumber(b) ? Std.parseInt(b) : null;
		if (na != null && nb != null) return na == nb ? 0 : (na < nb ? -1 : 1);
		if (na != null) return -1;
		if (nb != null) return 1;
		return a == b ? 0 : (a < b ? -1 : 1);
	}

	static function isNumber(text:String):Bool
	{
		return ~/^\d+$/.match(text);
	}

	static function number(text:Null<String>):Int
	{
		var value = text == null ? null : Std.parseInt(text);
		return value == null ? 0 : value;
	}

	static function parts(text:Null<String>):Array<String>
	{
		return text == null || text.length == 0 ? [] : text.split(".");
	}
}
