package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class PanProcessor extends BridgeFilterProcessor
{
	public var pan:Float;

	public function new(pan:Float = 0):Void
	{
		super();

		this.pan = pan;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		if (channels < 2)
		{
			return;
		}

		final value:Float = Math.max(-1, Math.min(1, pan));
		final angle:Float = (value + 1) * Math.PI / 4;
		final left:Float = Math.cos(angle) * Math.sqrt(2);
		final right:Float = Math.sin(angle) * Math.sqrt(2);

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;

			frames[offset] = frames[offset] * Math.min(1, left);
			frames[offset + 1] = frames[offset + 1] * Math.min(1, right);
		}
	}
}
