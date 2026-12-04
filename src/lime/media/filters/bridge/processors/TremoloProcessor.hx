package lime.media.filters.bridge.processors;

import lime.media.filters.bridge.BridgeFilterProcessor;
import lime.utils.Float32Array;

class TremoloProcessor extends BridgeFilterProcessor
{
	public var rate:Float;
	public var depth:Float;
	public var stereoPhase:Float;

	@:noCompletion private var __phase:Float = 0;

	public function new(rate:Float = 5, depth:Float = 0.5, stereoPhase:Float = 0):Void
	{
		super();

		this.rate = rate;
		this.depth = depth;
		this.stereoPhase = stereoPhase;
	}

	public function sync(bpm:Float, beatsPerCycle:Float = 1):Void
	{
		if (bpm > 0 && beatsPerCycle > 0) rate = bpm / 60 / beatsPerCycle;
	}

	public override function process(frames:Float32Array, frameCount:Int, channels:Int, sampleRate:Int):Void
	{
		final amount:Float = Math.max(0, Math.min(1, depth));
		final step:Float = Math.PI * 2 * Math.max(0, rate) / sampleRate;
		final offsetPhase:Float = stereoPhase * Math.PI * 2;

		for (frame in 0...frameCount)
		{
			final offset:Int = frame * channels;

			for (channel in 0...channels)
			{
				final phase:Float = __phase + (channel % 2 == 1 ? offsetPhase : 0);
				final gain:Float = 1 - amount * (0.5 - 0.5 * Math.cos(phase));
				frames[offset + channel] = frames[offset + channel] * gain;
			}

			__phase += step;
			if (__phase > Math.PI * 2) __phase -= Math.PI * 2;
		}
	}
}
