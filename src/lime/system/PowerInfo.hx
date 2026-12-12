package lime.system;

import lime.system.PowerState;

class PowerInfo
{
	public var percent:Int;
	public var state:PowerState;

	/**
		Seconds of battery left, or `-1` when unknown or plugged in.
	**/
	public var seconds:Int = -1;

	public function new():Void {}
}
