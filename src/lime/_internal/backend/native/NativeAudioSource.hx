package lime._internal.backend.native;

#if cpp
import cpp.Pointer;
#end

import lime.media.AudioFilter;
import lime.media.AudioManager;
import lime.media.AudioSource;
import lime.media.miniaudio.MAAudioBuffer;
import lime.media.miniaudio.MAAudioBufferConfig;
import lime.media.miniaudio.MAAudioRingBuffer;
import lime.media.miniaudio.MANode;
import lime.media.miniaudio.MASound;
import lime.media.miniaudio.MASoundConfig;

@:access(lime.media.AudioBuffer)
class NativeAudioSource
{
	private static var gathering:Int = 0;
	private static var gathered:Array<NativeAudioSource> = [];

	private var pendingStart:Bool = false;
	private var pendingTime:Float = -1;
	private var filters:Array<AudioFilter> = [];
	private var preRingBuffers:Array<MAAudioRingBuffer> = [];
	private var postRingBuffers:Array<MAAudioRingBuffer> = [];
	private var buffer:MAAudioBuffer;
	private var handle:MASound;
	private var parent:AudioSource;

	public function new(parent:AudioSource):Void
	{
		this.parent = parent;
	}

	public static function together(action:Void->Void):Void
	{
		gathering++;

		try
		{
			action();
		}
		catch (e:Dynamic)
		{
			finishGathering();

			throw e;
		}

		finishGathering();
	}

	private static function finishGathering():Void
	{
		if (--gathering > 0)
		{
			return;
		}

		final sources:Array<NativeAudioSource> = gathered;

		gathered = [];

		final sounds:Array<MASound> = [];
		final seconds:Array<Float> = [];
		final starts:Array<Int> = [];

		for (source in sources)
		{
			if (source.handle != null)
			{
				sounds.push(source.handle);
				seconds.push(source.pendingTime < 0 ? -1 : source.pendingTime / 1000.0);
				starts.push(source.pendingStart ? 1 : 0);
			}

			source.pendingStart = false;
			source.pendingTime = -1;
		}

		if (sounds.length > 0 && AudioManager.engine != null)
		{
			AudioManager.engine.apply_together(sounds, seconds, starts);
		}
	}

	private function gather():Void
	{
		if (!gathered.contains(this))
		{
			gathered.push(this);
		}
	}

	private function forgetPending():Void
	{
		if (pendingStart || pendingTime >= 0)
		{
			pendingStart = false;
			pendingTime = -1;
			gathered.remove(this);
		}
	}

	public function syncTo(leader:NativeAudioSource, offset:Float, start:Bool):Void
	{
		if (handle == null || leader == null || leader == this || leader.handle == null)
		{
			return;
		}

		if (gathering > 0 && (leader.pendingStart || leader.pendingTime >= 0))
		{
			setCurrentTime(leader.getCurrentTime() + offset);

			if (start)
			{
				play();
			}

			return;
		}

		gathered.remove(this);

		pendingStart = pendingStart || start;

		if (AudioManager.engine != null)
		{
			AudioManager.engine.apply_together([handle], [offset / 1000.0], [pendingStart ? 1 : 0], leader.handle);
		}

		pendingStart = false;
		pendingTime = -1;
	}

	public function dispose():Void
	{
		forgetPending();

		if (handle != null)
		{
			handle.stop();
			handle.uninit();
			handle = null;

			parent.buffer.__audioSources.remove(parent);
		}

		for (filter in filters)
		{
			final outputNode:MANode = filter.outputNode;

			if (outputNode != null)
			{
				outputNode.detach_output_bus(0);
			}
		}

		filters = [];

		if (buffer != null)
		{
			buffer.uninit();
			buffer = null;
		}

		preRingBuffers = [];

		postRingBuffers = [];
	}

	public function init():Void
	{
		if (handle == null)
		{
			if (parent.buffer.__srcMADecoder != null)
			{
				final config:MASoundConfig = MASoundConfig.init();

				config.flags = MASound.FLAG_NO_SPATIALIZATION;
				config.pDataSource = parent.buffer.__srcMADecoder;
				config.pNotifications.onAtEnd = sound_atEnd;

				handle = MASound.init(AudioManager.engine, config);
			}
			else if (parent.buffer.__srcMAAudioBuffer != null)
			{
				final config:MASoundConfig = MASoundConfig.init();

				config.flags = MASound.FLAG_NO_SPATIALIZATION;
				config.pDataSource = parent.buffer.__srcMAAudioBuffer;
				config.pNotifications.onAtEnd = sound_atEnd;

				handle = MASound.init(AudioManager.engine, config);
			}
			else if (parent.buffer.__srcMAAudioRingBuffer != null)
			{
				final config:MASoundConfig = MASoundConfig.init();

				config.flags = MASound.FLAG_NO_SPATIALIZATION;
				config.pDataSource = parent.buffer.__srcMAAudioRingBuffer;
				config.pNotifications.onAtEnd = sound_atEnd;

				handle = MASound.init(AudioManager.engine, config);
			}
			else if (parent.buffer.data != null && parent.buffer.data.length > 0)
			{
				if (buffer == null)
				{
					buffer = MAAudioBuffer.init(MAAudioBufferConfig.init(parent.buffer.format, parent.buffer.channels, parent.buffer.sampleRate,
						parent.buffer.frames, #if cpp Pointer.ofArray(parent.buffer.data.buffer.getData()) #else null #end));
				}

				final config:MASoundConfig = MASoundConfig.init();

				config.flags = MASound.FLAG_NO_SPATIALIZATION;
				config.pDataSource = buffer;
				config.pNotifications.onAtEnd = sound_atEnd;

				handle = MASound.init(AudioManager.engine, config);
			}

			if (handle != null)
			{
				for (ringBuffer in preRingBuffers)
				{
					handle.add_tap(ringBuffer, false);
				}

				for (ringBuffer in postRingBuffers)
				{
					handle.add_tap(ringBuffer, true);
				}

				if (filters.length > 0)
				{
					rebuildFilterChain();
				}

				parent.buffer.__audioSources.push(parent);
			}
		}
	}

	public function play():Void
	{
		if (handle != null)
		{
			if (gathering > 0)
			{
				pendingStart = true;

				gather();

				return;
			}

			handle.start();
		}
	}

	public function pause():Void
	{
		if (pendingStart)
		{
			pendingStart = false;
		}

		if (handle != null)
		{
			handle.stop();
		}
	}

	public function stop():Void
	{
		forgetPending();

		if (handle != null)
		{
			handle.stop();

			handle.seek_to_pcm_frame(0);
		}
	}

	public function addFilter(filter:AudioFilter):Bool
	{
		if (filter == null)
		{
			return false;
		}

		if (!filters.contains(filter))
		{
			filters.push(filter);

			if (!rebuildFilterChain())
			{
				filters.remove(filter);

				rebuildFilterChain();

				return false;
			}
		}

		return true;
	}

	public function removeFilter(filter:AudioFilter):Void
	{
		if (filter != null && filters.remove(filter))
		{
			rebuildFilterChain();

			final outputNode:MANode = filter.outputNode;

			if (outputNode != null)
			{
				outputNode.detach_output_bus(0);
			}
		}
	}

	public function addPreRingBuffer(rb:MAAudioRingBuffer):Bool
	{
		if (preRingBuffers.contains(rb))
			return true;

		if (handle != null && !handle.add_tap(rb, false))
			return false;

		preRingBuffers.push(rb);

		return true;
	}

	public function removePreRingBuffer(rb:MAAudioRingBuffer):Void
	{
		if (preRingBuffers.remove(rb))
		{
			if (handle != null)
			{
				handle.remove_tap(rb, false);
			}
		}
	}

	public function addPostRingBuffer(rb:MAAudioRingBuffer):Bool
	{
		if (postRingBuffers.contains(rb))
			return true;

		if (handle != null && !handle.add_tap(rb, true))
			return false;

		postRingBuffers.push(rb);

		return true;
	}

	public function removePostRingBuffer(rb:MAAudioRingBuffer):Void
	{
		if (postRingBuffers.remove(rb))
		{
			if (handle != null)
			{
				handle.remove_tap(rb, true);
			}
		}
	}

	private function rebuildFilterChain():Bool
	{
		if (handle != null)
		{
			final endpoint:MANode = AudioManager.engine.get_endpoint();

			if (endpoint == null)
			{
				return false;
			}

			final active:Array<AudioFilter> = [];

			for (filter in filters)
			{
				if (filter != null && filter.inputNode != null && filter.outputNode != null && !active.contains(filter))
				{
					active.push(filter);
				}
			}

			final sources:Array<MANode> = [handle];
			final targets:Array<MANode> = [];

			for (filter in active)
			{
				targets.push(filter.inputNode);
				sources.push(filter.outputNode);
			}

			targets.push(endpoint);

			for (source in sources)
			{
				source.detach_output_bus(0);
			}

			for (i in 0...sources.length)
			{
				if (sources[i].attach_output_bus(0, targets[i], 0) != SUCCESS)
				{
					for (j in 0...i)
					{
						sources[j].detach_output_bus(0);
					}

					return false;
				}
			}
		}

		return true;
	}

	// Event Handlers

	private function sound_atEnd():Void
	{
		parent.onComplete.dispatch();
	}

	// Get & Set Methods
	public function getLength():Float
	{
		return handle != null ? handle.get_length_in_seconds() * 1000.0 : 0;
	}

	public function getCurrentTime():Float
	{
		if (pendingTime >= 0)
		{
			return pendingTime;
		}

		return handle != null ? handle.get_cursor_in_seconds() * 1000.0 : 0;
	}

	public function getSmoothTime():Float
	{
		if (handle == null || pendingTime >= 0 || pendingStart)
		{
			return getCurrentTime();
		}

		return Math.min(handle.get_smooth_cursor_in_seconds() * 1000.0, getLength());
	}

	public function setCurrentTime(value:Float):Float
	{
		if (handle != null)
		{
			if (gathering > 0)
			{
				pendingTime = Math.max(value, 0);

				gather();

				return value;
			}

			handle.seek_to_second(value / 1000.0);
		}

		return value;
	}

	public function getGain():Float
	{
		return handle != null ? handle.get_volume() : 1;
	}

	public function setGain(value:Float):Float
	{
		if (handle != null)
		{
			handle.set_volume(value);
		}

		return value;
	}

	public function getPitch():Float
	{
		return handle != null ? handle.get_pitch() : 1;
	}

	public function setPitch(value:Float):Float
	{
		if (handle != null)
		{
			handle.set_pitch(value);
		}

		return value;
	}

	public function getPan():Float
	{
		return handle != null ? handle.get_pan() : 0;
	}

	public function setPan(value:Float):Float
	{
		if (handle != null)
		{
			handle.set_pan(value);
		}

		return value;
	}

	public function getLoop():Bool
	{
		return handle != null ? handle.is_looping() : false;
	}

	public function setLoop(value:Bool):Bool
	{
		if (handle != null)
		{
			handle.set_looping(value);
		}

		return value;
	}

	public function getPlaying():Bool
	{
		return handle != null ? pendingStart || handle.is_playing() : false;
	}
}
