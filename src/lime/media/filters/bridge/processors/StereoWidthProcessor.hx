package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class StereoWidthProcessor extends BridgeFilterProcessor
{
	public var width:Float;

	public function new(width:Float = 1):Void
	{
		super();

		this.width = width;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		if (channels < 2)
		{
			return;
		}

		final value:Float = Math.max(0, Math.min(2, width));

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;
			final mid:Float = (frames[offset] + frames[offset + 1]) * 0.5;
			final side:Float = (frames[offset] - frames[offset + 1]) * 0.5 * value;

			frames[offset] = mid + side;
			frames[offset + 1] = mid - side;
		}
	}
}
