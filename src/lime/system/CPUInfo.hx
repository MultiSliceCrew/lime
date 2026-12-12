package lime.system;

/**
	The processor and memory of the device, from `System.getCPUInfo()`.
**/
class CPUInfo
{
	/**
		Logical cores, or 0 when unknown.
	**/
	public var cores:Int = 0;

	/**
		The processor name, such as "AMD Ryzen 7 5800X 8-Core Processor" or "Apple M2", or an empty string when unknown.
	**/
	public var name:String = "";

	/**
		The graphics adapter name on Windows, from the system. Empty elsewhere: read the renderer from the graphics context.
	**/
	public var gpu:String = "";

	public var cacheLineSize:Int = 0;

	/**
		System memory in megabytes, or 0 when unknown.
	**/
	public var ram:Int = 0;

	public var simdAlignment:Int = 0;

	/**
		The SIMD instruction sets the processor supports, such as "SSE4.2", "AVX2" or "NEON".
	**/
	public var features:Array<String> = [];

	public function new():Void {}

	public function has(feature:String):Bool
	{
		return features.indexOf(feature) >= 0;
	}

	public function toString():String
	{
		return (name.length > 0 ? '$name, ' : '') + '$cores cores, $ram MB' + (features.length > 0 ? ', ' + features.join(' ') : '');
	}
}
