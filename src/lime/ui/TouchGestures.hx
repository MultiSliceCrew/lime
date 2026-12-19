package lime.ui;

import haxe.Timer;
import lime.app.Application;
import lime.app.Event;

enum abstract SwipeDirection(Int) from Int to Int
{
	var LEFT = 0;
	var RIGHT = 1;
	var UP = 2;
	var DOWN = 3;

	public function toString():String
	{
		return switch ((cast this : SwipeDirection))
		{
			case LEFT: "left";
			case RIGHT: "right";
			case UP: "up";
			default: "down";
		}
	}
}

private typedef TrackedTouch =
{
	var id:Int;
	var startX:Float;
	var startY:Float;
	var x:Float;
	var y:Float;
	var startTime:Float;
	var lastTime:Float;
	var lastX:Float;
	var lastY:Float;
	var velocityX:Float;
	var velocityY:Float;
	var moved:Bool;
}

class TouchGestures
{
	public static var onTap(default, null):Event<Float->Float->Int->Void> = new Event<Float->Float->Int->Void>();
	public static var onDoubleTap(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();
	public static var onLongPress(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();
	public static var onSwipe(default, null):Event<SwipeDirection->Float->Float->Float->Void> = new Event<SwipeDirection->Float->Float->Float->Void>();
	public static var onPanStart(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();
	public static var onPan(default, null):Event<Float->Float->Float->Float->Void> = new Event<Float->Float->Float->Float->Void>();
	public static var onPanEnd(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();
	public static var onPinch(default, null):Event<Float->Float->Float->Void> = new Event<Float->Float->Float->Void>();
	public static var onRotate(default, null):Event<Float->Float->Float->Void> = new Event<Float->Float->Float->Void>();
	public static var onTwoFingerEnd(default, null):Event<Float->Float->Void> = new Event<Float->Float->Void>();

	public static var tapSlop:Float = 0.02;
	public static var tapTime:Float = 0.3;
	public static var doubleTapTime:Float = 0.3;
	public static var doubleTapSlop:Float = 0.05;
	public static var longPressTime:Float = 0.5;
	public static var swipeDistance:Float = 0.08;
	public static var swipeVelocity:Float = 0.6;
	public static var aspect:Float = 1;

	public static var active(default, null):Bool = false;
	public static var fingers(get, never):Int;
	public static var scale(default, null):Float = 1;
	public static var rotation(default, null):Float = 0;
	public static var panning(default, null):Bool = false;

	static var touches:Map<Int, TrackedTouch> = new Map();
	static var order:Array<Int> = [];
	static var lastTapTime:Float = -1;
	static var lastTapX:Float = 0;
	static var lastTapY:Float = 0;
	static var longPressFired:Bool = false;
	static var maxFingers:Int = 0;
	static var startDistance:Float = 0;
	static var startAngle:Float = 0;
	static var lastScale:Float = 1;
	static var lastRotation:Float = 0;

	public static function start():Void
	{
		if (active) return;
		active = true;
		Touch.onStart.add(onStart);
		Touch.onMove.add(onMove);
		Touch.onEnd.add(onEnd);
		Touch.onCancel.add(onCancel);
		if (Application.current != null) Application.current.onUpdate.add(update);
		var window = Application.current != null ? Application.current.window : null;
		if (window != null && window.height > 0) aspect = window.width / window.height;
	}

	public static function stop():Void
	{
		if (!active) return;
		active = false;
		Touch.onStart.remove(onStart);
		Touch.onMove.remove(onMove);
		Touch.onEnd.remove(onEnd);
		Touch.onCancel.remove(onCancel);
		if (Application.current != null) Application.current.onUpdate.remove(update);
		reset();
	}

	public static function reset():Void
	{
		touches.clear();
		order = [];
		panning = false;
		longPressFired = false;
		maxFingers = 0;
		scale = 1;
		rotation = 0;
	}

	static function onStart(touch:Touch):Void
	{
		var now:Float = Timer.stamp();
		touches.set(touch.id, {
			id: touch.id,
			startX: touch.x,
			startY: touch.y,
			x: touch.x,
			y: touch.y,
			startTime: now,
			lastTime: now,
			lastX: touch.x,
			lastY: touch.y,
			velocityX: 0,
			velocityY: 0,
			moved: false
		});
		order.push(touch.id);
		if (order.length == 1)
		{
			longPressFired = false;
			maxFingers = 1;
		}
		if (order.length > maxFingers) maxFingers = order.length;
		if (order.length == 2) beginTwoFinger();
	}

	static function onMove(touch:Touch):Void
	{
		var tracked:Null<TrackedTouch> = touches.get(touch.id);
		if (tracked == null) return;
		var now:Float = Timer.stamp();
		var dt:Float = now - tracked.lastTime;
		if (dt > 0)
		{
			tracked.velocityX = tracked.velocityX * 0.4 + ((touch.x - tracked.lastX) / dt) * 0.6;
			tracked.velocityY = tracked.velocityY * 0.4 + ((touch.y - tracked.lastY) / dt) * 0.6;
		}
		tracked.lastTime = now;
		tracked.lastX = touch.x;
		tracked.lastY = touch.y;
		tracked.x = touch.x;
		tracked.y = touch.y;

		if (!tracked.moved && distance(tracked.startX, tracked.startY, touch.x, touch.y) > tapSlop) tracked.moved = true;

		if (order.length == 1 && tracked.moved && !longPressFired)
		{
			if (!panning)
			{
				panning = true;
				onPanStart.dispatch(tracked.startX, tracked.startY);
			}
			onPan.dispatch(touch.x, touch.y, touch.x - tracked.startX, touch.y - tracked.startY);
		}
		else if (order.length >= 2)
		{
			updateTwoFinger();
		}
	}

	static function onEnd(touch:Touch):Void
	{
		var tracked:Null<TrackedTouch> = touches.get(touch.id);
		if (tracked == null) return;
		var now:Float = Timer.stamp();
		tracked.x = touch.x;
		tracked.y = touch.y;

		var wasTwoFinger:Bool = order.length == 2;
		touches.remove(touch.id);
		order.remove(touch.id);

		if (wasTwoFinger) onTwoFingerEnd.dispatch(scale, rotation);

		if (order.length > 0) return;

		if (panning)
		{
			panning = false;
			onPanEnd.dispatch(tracked.velocityX, tracked.velocityY);
		}

		if (longPressFired || maxFingers > 1) return;

		var duration:Float = now - tracked.startTime;
		var dx:Float = tracked.x - tracked.startX;
		var dy:Float = (tracked.y - tracked.startY) / aspect;
		var traveled:Float = Math.sqrt(dx * dx + dy * dy);

		if (!tracked.moved && duration <= tapTime)
		{
			if (lastTapTime >= 0 && now - lastTapTime <= doubleTapTime && distance(lastTapX, lastTapY, tracked.x, tracked.y) <= doubleTapSlop)
			{
				lastTapTime = -1;
				onDoubleTap.dispatch(tracked.x, tracked.y);
			}
			else
			{
				lastTapTime = now;
				lastTapX = tracked.x;
				lastTapY = tracked.y;
				onTap.dispatch(tracked.x, tracked.y, 1);
			}
			return;
		}

		var speed:Float = Math.sqrt(tracked.velocityX * tracked.velocityX + tracked.velocityY * tracked.velocityY);
		if (traveled >= swipeDistance && (speed >= swipeVelocity || traveled / Math.max(0.001, duration) >= swipeVelocity))
		{
			var direction:SwipeDirection = Math.abs(dx) >= Math.abs(dy) ? (dx < 0 ? LEFT : RIGHT) : (dy < 0 ? UP : DOWN);
			onSwipe.dispatch(direction, traveled, tracked.velocityX, tracked.velocityY);
		}
	}

	static function onCancel(touch:Touch):Void
	{
		touches.remove(touch.id);
		order.remove(touch.id);
		if (order.length == 0)
		{
			if (panning) onPanEnd.dispatch(0, 0);
			panning = false;
		}
	}

	static function update(_:Float):Void
	{
		if (order.length != 1 || longPressFired) return;
		var tracked:Null<TrackedTouch> = touches.get(order[0]);
		if (tracked == null || tracked.moved) return;
		if (Timer.stamp() - tracked.startTime >= longPressTime)
		{
			longPressFired = true;
			onLongPress.dispatch(tracked.x, tracked.y);
		}
	}

	static function beginTwoFinger():Void
	{
		var a:TrackedTouch = touches.get(order[0]);
		var b:TrackedTouch = touches.get(order[1]);
		startDistance = Math.max(0.0001, distance(a.x, a.y, b.x, b.y));
		startAngle = angle(a, b);
		scale = 1;
		rotation = 0;
		lastScale = 1;
		lastRotation = 0;
		if (panning)
		{
			panning = false;
			onPanEnd.dispatch(0, 0);
		}
	}

	static function updateTwoFinger():Void
	{
		var a:Null<TrackedTouch> = touches.get(order[0]);
		var b:Null<TrackedTouch> = touches.get(order[1]);
		if (a == null || b == null) return;
		var centerX:Float = (a.x + b.x) / 2;
		var centerY:Float = (a.y + b.y) / 2;

		scale = distance(a.x, a.y, b.x, b.y) / startDistance;
		var delta:Float = angle(a, b) - startAngle;
		while (delta > Math.PI)
			delta -= Math.PI * 2;
		while (delta < -Math.PI)
			delta += Math.PI * 2;
		rotation = delta * 180 / Math.PI;

		if (Math.abs(scale - lastScale) > 0.001)
		{
			lastScale = scale;
			onPinch.dispatch(scale, centerX, centerY);
		}
		if (Math.abs(rotation - lastRotation) > 0.1)
		{
			lastRotation = rotation;
			onRotate.dispatch(rotation, centerX, centerY);
		}
	}

	static inline function angle(a:TrackedTouch, b:TrackedTouch):Float
	{
		return Math.atan2((b.y - a.y) / aspect, b.x - a.x);
	}

	static inline function distance(x1:Float, y1:Float, x2:Float, y2:Float):Float
	{
		var dx:Float = x2 - x1;
		var dy:Float = (y2 - y1) / aspect;
		return Math.sqrt(dx * dx + dy * dy);
	}

	static function get_fingers():Int
	{
		return order.length;
	}
}
