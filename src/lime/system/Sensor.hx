package lime.system;

import lime._internal.backend.native.NativeCFFI;
import lime.app.Event;
#if (js && html5)
import js.Browser;
#end

@:access(lime._internal.backend.native.NativeCFFI)
class Sensor
{
	private static var devices:Map<Int, Sensor> = new Map<Int, Sensor>();

	public static var openSensors(get, never):Array<Sensor>;

	public var id(default, null):Int;

	public var name(get, never):String;

	public var type(get, never):SensorType;

	public var opened(get, never):Bool;

	public var x(default, null):Float = 0;

	public var y(default, null):Float = 0;

	public var z(default, null):Float = 0;

	public var onUpdate:Event<Float->Float->Float->Void> = new Event<Float->Float->Float->Void>();

	public function new(id:Int):Void
	{
		this.id = id;
	}

	public static function getSensors(type:SensorType = null):Array<Sensor>
	{
		final sensors:Array<Sensor> = [];

		for (id in __getIDs())
		{
			final sensor = devices.exists(id) ? devices.get(id) : new Sensor(id);

			if (type == null || sensor.type == type)
			{
				sensors.push(sensor);
			}
		}

		return sensors;
	}

	public static function getDefault(type:SensorType):Sensor
	{
		var first:Sensor = null;

		for (sensor in getSensors(type))
		{
			if (sensor.opened) return sensor;
			if (first == null) first = sensor;
		}

		return first;
	}

	public static function closeAll():Void
	{
		for (sensor in openSensors)
		{
			sensor.close();
		}
	}

	public function open():Bool
	{
		if (devices.exists(this.id))
		{
			return devices.get(this.id) == this;
		}

		if (!__open())
		{
			return false;
		}

		devices.set(this.id, this);

		return true;
	}

	public function close():Bool
	{
		if (devices.get(this.id) != this || !__close())
		{
			return false;
		}

		devices.remove(this.id);

		return true;
	}

	@:noCompletion private static function __getIDs():Array<Int>
	{
		#if (lime_cffi && !macro)
		final ids:Array<Int> = NativeCFFI.lime_sensor_get_devices();

		return ids != null ? ids : [];
		#elseif (js && html5)
		final ids:Array<Int> = [];

		if (Reflect.hasField(Browser.window, "DeviceMotionEvent")) ids.push(HTML5_ACCEL);
		if (Reflect.hasField(Browser.window, "DeviceOrientationEvent")) ids.push(HTML5_GYRO);

		return ids;
		#else
		return [];
		#end
	}

	@:noCompletion private function __open():Bool
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_sensor_open(this.id);
		#elseif (js && html5)
		final motion = this.id == HTML5_ACCEL;

		if (!motion && this.id != HTML5_GYRO)
		{
			return false;
		}

		__listener = motion ? __handleMotion : __handleOrientation;

		final event:Dynamic = Reflect.field(Browser.window, motion ? "DeviceMotionEvent" : "DeviceOrientationEvent");

		if (event != null && Reflect.isFunction(event.requestPermission))
		{
			try
			{
				event.requestPermission().then(function(_) {}, function(_) {});
			}
			catch (e:Dynamic) {}
		}

		Browser.window.addEventListener(motion ? "devicemotion" : "deviceorientation", __listener, false);

		return true;
		#else
		return false;
		#end
	}

	@:noCompletion private function __close():Bool
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_sensor_close(this.id);
		#elseif (js && html5)
		Browser.window.removeEventListener(this.id == HTML5_ACCEL ? "devicemotion" : "deviceorientation", __listener, false);
		__listener = null;

		return true;
		#else
		return false;
		#end
	}

	@:noCompletion private function __update(x:Float, y:Float, z:Float):Void
	{
		this.x = x;
		this.y = y;
		this.z = z;

		onUpdate.dispatch(x, y, z);
	}

	#if (js && html5)
	@:noCompletion private static inline final HTML5_ACCEL:Int = 1;
	@:noCompletion private static inline final HTML5_GYRO:Int = 2;

	@:noCompletion private var __listener:Dynamic->Void;

	@:noCompletion private function __handleMotion(event:Dynamic):Void
	{
		final motion:Dynamic = event.accelerationIncludingGravity;

		if (motion != null && motion.x != null)
		{
			__update(motion.x, motion.y, motion.z);
		}
	}

	@:noCompletion private function __handleOrientation(event:Dynamic):Void
	{
		if (event.beta != null)
		{
			__update(event.beta, event.gamma, event.alpha != null ? event.alpha : 0);
		}
	}
	#end

	@:noCompletion private static function get_openSensors():Array<Sensor>
	{
		return [for (sensor in devices) sensor];
	}

	@:noCompletion private inline function get_opened():Bool
	{
		return devices.get(this.id) == this;
	}

	@:noCompletion private function get_name():String
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_sensor_get_device_name(this.id);
		#elseif (js && html5)
		return this.id == HTML5_ACCEL ? "Accelerometer" : this.id == HTML5_GYRO ? "Gyroscope" : null;
		#else
		return null;
		#end
	}

	@:noCompletion private function get_type():SensorType
	{
		#if (lime_cffi && !macro)
		return NativeCFFI.lime_sensor_get_device_type(this.id);
		#elseif (js && html5)
		return this.id == HTML5_ACCEL ? ACCEL : this.id == HTML5_GYRO ? GYRO : INVALID;
		#else
		return UNKNOWN;
		#end
	}
}
