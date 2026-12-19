package lime.media;

import haxe.Timer;
import lime.app.Application;
import lime.app.Event;

typedef AudioFade =
{
	var source:AudioSource;
	var from:Float;
	var to:Float;
	var start:Float;
	var duration:Float;
	var ease:Float->Float;
	var stopAtEnd:Bool;
	var onComplete:Null<Void->Void>;
}

class AudioFader
{
	public static var onFadeComplete(default, null):Event<AudioSource->Void> = new Event<AudioSource->Void>();

	public static var duckLevel(default, null):Float = 1;
	public static var ducking(get, never):Bool;

	static var fades:Array<AudioFade> = [];
	static var duckSources:Array<AudioSource> = [];
	static var duckBase:Map<AudioSource, Float> = new Map();
	static var duckFrom:Float = 1;
	static var duckTo:Float = 1;
	static var duckStart:Float = 0;
	static var duckDuration:Float = 0;
	static var duckReleaseAt:Float = -1;
	static var duckReleaseDuration:Float = 0;
	static var listening:Bool = false;

	public static function linear(t:Float):Float
	{
		return t;
	}

	public static function smooth(t:Float):Float
	{
		return t * t * (3 - 2 * t);
	}

	public static function equalPowerIn(t:Float):Float
	{
		return Math.sin(t * Math.PI / 2);
	}

	public static function equalPowerOut(t:Float):Float
	{
		return 1 - Math.cos(t * Math.PI / 2);
	}

	public static function fadeTo(source:AudioSource, gain:Float, seconds:Float, ?ease:Float->Float, stopAtEnd:Bool = false, ?onComplete:Void->Void):Void
	{
		if (source == null) return;
		cancel(source);

		if (seconds <= 0)
		{
			setGain(source, gain);
			if (stopAtEnd) source.stop();
			if (onComplete != null) onComplete();
			onFadeComplete.dispatch(source);
			return;
		}

		fades.push({
			source: source,
			from: getGain(source),
			to: gain,
			start: Timer.stamp(),
			duration: seconds,
			ease: ease != null ? ease : linear,
			stopAtEnd: stopAtEnd,
			onComplete: onComplete
		});
		listen();
	}

	public static function fadeIn(source:AudioSource, seconds:Float, gain:Float = 1, ?ease:Float->Float, ?onComplete:Void->Void):Void
	{
		if (source == null) return;
		setGain(source, 0);
		source.play();
		fadeTo(source, gain, seconds, ease, false, onComplete);
	}

	public static function fadeOut(source:AudioSource, seconds:Float, stop:Bool = true, ?ease:Float->Float, ?onComplete:Void->Void):Void
	{
		fadeTo(source, 0, seconds, ease, stop, onComplete);
	}

	public static function crossfade(from:AudioSource, to:AudioSource, seconds:Float, gain:Float = 1, ?onComplete:Void->Void):Void
	{
		if (to != null) fadeIn(to, seconds, gain, equalPowerIn);
		if (from != null) fadeTo(from, 0, seconds, equalPowerOut, true, onComplete);
		else if (onComplete != null) onComplete();
	}

	public static function cancel(source:AudioSource):Void
	{
		var i:Int = fades.length;
		while (i-- > 0)
			if (fades[i].source == source) fades.splice(i, 1);
	}

	public static function isFading(source:AudioSource):Bool
	{
		for (fade in fades)
			if (fade.source == source) return true;
		return false;
	}

	public static function addDuckable(source:AudioSource):Void
	{
		if (source == null || duckSources.indexOf(source) != -1) return;
		duckSources.push(source);
		duckBase.set(source, source.gain);
		source.gain = source.gain * duckLevel;
	}

	public static function removeDuckable(source:AudioSource):Void
	{
		if (!duckSources.remove(source)) return;
		var base:Null<Float> = duckBase.get(source);
		duckBase.remove(source);
		if (base != null) source.gain = base;
	}

	public static function duck(level:Float = 0.3, seconds:Float = 0.15, hold:Float = 0, release:Float = 0.4):Void
	{
		duckFrom = duckLevel;
		duckTo = Math.max(0, Math.min(1, level));
		duckStart = Timer.stamp();
		duckDuration = Math.max(0, seconds);
		duckReleaseAt = hold > 0 ? duckStart + duckDuration + hold : -1;
		duckReleaseDuration = release;
		if (duckDuration == 0) applyDuck(duckTo);
		listen();
	}

	public static function unduck(seconds:Float = 0.4):Void
	{
		duckFrom = duckLevel;
		duckTo = 1;
		duckStart = Timer.stamp();
		duckDuration = Math.max(0, seconds);
		duckReleaseAt = -1;
		if (duckDuration == 0) applyDuck(1);
		listen();
	}

	static function getGain(source:AudioSource):Float
	{
		var base:Null<Float> = duckBase.get(source);
		return base != null ? base : source.gain;
	}

	static function setGain(source:AudioSource, gain:Float):Void
	{
		if (duckBase.exists(source))
		{
			duckBase.set(source, gain);
			source.gain = gain * duckLevel;
		}
		else
		{
			source.gain = gain;
		}
	}

	static function applyDuck(level:Float):Void
	{
		duckLevel = level;
		for (source in duckSources)
		{
			var base:Null<Float> = duckBase.get(source);
			if (base != null) source.gain = base * level;
		}
	}

	static function listen():Void
	{
		if (listening || Application.current == null) return;
		listening = true;
		Application.current.onUpdate.add(update);
	}

	static function update(_:Float):Void
	{
		var now:Float = Timer.stamp();

		var i:Int = 0;
		while (i < fades.length)
		{
			var fade:AudioFade = fades[i];
			var t:Float = Math.min(1, (now - fade.start) / fade.duration);
			var eased:Float = fade.ease(t);
			setGain(fade.source, fade.from + (fade.to - fade.from) * eased);
			if (t >= 1)
			{
				fades.splice(i, 1);
				if (fade.stopAtEnd) fade.source.stop();
				if (fade.onComplete != null) fade.onComplete();
				onFadeComplete.dispatch(fade.source);
				continue;
			}
			i++;
		}

		var duckActive:Bool = false;
		if (duckLevel != duckTo)
		{
			var t:Float = duckDuration <= 0 ? 1 : Math.min(1, (now - duckStart) / duckDuration);
			applyDuck(duckFrom + (duckTo - duckFrom) * smooth(t));
			duckActive = t < 1;
		}
		if (duckReleaseAt > 0)
		{
			duckActive = true;
			if (now >= duckReleaseAt) unduck(duckReleaseDuration);
		}

		if (fades.length == 0 && !duckActive && duckLevel == duckTo)
		{
			listening = false;
			Application.current.onUpdate.remove(update);
		}
	}

	static function get_ducking():Bool
	{
		return duckLevel < 1 || duckTo < 1;
	}
}
