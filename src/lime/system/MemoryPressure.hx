package lime.system;

enum abstract MemoryPressure(Int) from Int to Int
{
	var NORMAL = 0;
	var MODERATE = 1;
	var HIGH = 2;
	var CRITICAL = 3;

	@:op(A > B) static function gt(a:MemoryPressure, b:MemoryPressure):Bool;
	@:op(A >= B) static function gte(a:MemoryPressure, b:MemoryPressure):Bool;
	@:op(A < B) static function lt(a:MemoryPressure, b:MemoryPressure):Bool;

	public function toString():String
	{
		return switch (cast this : MemoryPressure)
		{
			case NORMAL: "normal";
			case MODERATE: "moderate";
			case HIGH: "high";
			case CRITICAL: "critical";
		};
	}
}
