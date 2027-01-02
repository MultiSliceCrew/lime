package lime.system;

import lime.system.PowerState;

class PowerInfo
{
	public var percent(default, null):Int;
	public var state(default, null):PowerState;

	/**
		Seconds of battery left, or `-1` when unknown or plugged in.
	**/
	public var seconds(default, null):Int = -1;

	@:noCompletion
	private function new():Void {}

	public static function fromDynamic(object:Dynamic):PowerInfo
	{
		if (object != null)
		{
			var result:PowerInfo = new PowerInfo();
			result.percent = object.percent;
			result.state = object.state;
			if (object.seconds != null) result.seconds = object.seconds;
			return result;
		}

		return null;
	}
}
