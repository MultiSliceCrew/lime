package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class BitCrushProcessor extends BridgeFilterProcessor
{
	public var bits:Int;
	public var downsample:Int;
	public var mix:Float;

	@:noCompletion private var __held:Array<Float> = [];
	@:noCompletion private var __counter:Int = 0;

	public function new(bits:Int = 8, downsample:Int = 1, mix:Float = 1):Void
	{
		super();

		this.bits = bits;
		this.downsample = downsample;
		this.mix = mix;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final levels:Float = Math.pow(2, Math.max(1, Math.min(bits, 24)) - 1);
		final rate:Int = downsample < 1 ? 1 : downsample;
		final wet:Float = Math.max(0, Math.min(1, mix));

		while (__held.length < channels)
		{
			__held.push(0);
		}

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;
			final sample:Bool = __counter == 0;

			for (channel in 0...channels)
			{
				final dry:Float = frames[offset + channel];

				if (sample)
				{
					__held[channel] = Math.round(dry * levels) / levels;
				}

				frames[offset + channel] = dry + (__held[channel] - dry) * wet;
			}

			__counter = (__counter + 1) % rate;
		}
	}
}
