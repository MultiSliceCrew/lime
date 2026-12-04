package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class CallbackProcessor extends BridgeFilterProcessor
{
	public var callback:(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int) -> Void;

	public function new(callback:(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int) -> Void):Void
	{
		super();

		this.callback = callback;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final current = callback;

		if (current != null)
		{
			current(frames, frameCount, channels, sampleRate);
		}
	}
}
