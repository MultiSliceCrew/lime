package lime.math;

class Quaternion
{
	public var x:Float;
	public var y:Float;
	public var z:Float;
	public var w:Float;

	public var length(get, never):Float;

	public function new(x:Float = 0, y:Float = 0, z:Float = 0, w:Float = 1)
	{
		this.x = x;
		this.y = y;
		this.z = z;
		this.w = w;
	}

	public static function identity():Quaternion
	{
		return new Quaternion();
	}

	public static function fromAxisAngle(ax:Float, ay:Float, az:Float, degrees:Float):Quaternion
	{
		final len = Math.sqrt(ax * ax + ay * ay + az * az);
		if (len == 0) return identity();
		final half = degrees * Math.PI / 360;
		final s = Math.sin(half) / len;
		return new Quaternion(ax * s, ay * s, az * s, Math.cos(half));
	}

	public static function fromEuler(pitch:Float, yaw:Float, roll:Float):Quaternion
	{
		final p = pitch * Math.PI / 360;
		final y = yaw * Math.PI / 360;
		final r = roll * Math.PI / 360;
		final cp = Math.cos(p), sp = Math.sin(p);
		final cy = Math.cos(y), sy = Math.sin(y);
		final cr = Math.cos(r), sr = Math.sin(r);
		return new Quaternion(sp * cy * cr + cp * sy * sr, cp * sy * cr - sp * cy * sr, cp * cy * sr - sp * sy * cr, cp * cy * cr + sp * sy * sr);
	}

	public function toEuler():Vector4
	{
		final sinp = 2 * (w * x - y * z);
		final pitch = Math.abs(sinp) >= 1 ? (sinp > 0 ? 90 : -90) : Math.asin(sinp) * 180 / Math.PI;
		final yaw = Math.atan2(2 * (w * y + x * z), 1 - 2 * (x * x + y * y)) * 180 / Math.PI;
		final roll = Math.atan2(2 * (w * z + x * y), 1 - 2 * (x * x + z * z)) * 180 / Math.PI;
		return new Vector4(pitch, yaw, roll);
	}

	public function multiply(other:Quaternion):Quaternion
	{
		return new Quaternion(w * other.x + x * other.w + y * other.z - z * other.y, w * other.y - x * other.z + y * other.w + z * other.x,
			w * other.z + x * other.y - y * other.x + z * other.w, w * other.w - x * other.x - y * other.y - z * other.z);
	}

	public function conjugate():Quaternion
	{
		return new Quaternion(-x, -y, -z, w);
	}

	public function inverse():Quaternion
	{
		final l2 = x * x + y * y + z * z + w * w;
		if (l2 == 0) return identity();
		return new Quaternion(-x / l2, -y / l2, -z / l2, w / l2);
	}

	public function normalize():Quaternion
	{
		final l = length;
		if (l > 0)
		{
			x /= l;
			y /= l;
			z /= l;
			w /= l;
		}
		return this;
	}

	public function dot(other:Quaternion):Float
	{
		return x * other.x + y * other.y + z * other.z + w * other.w;
	}

	public function angleTo(other:Quaternion):Float
	{
		final d = Math.min(1, Math.abs(dot(other)));
		return 2 * Math.acos(d) * 180 / Math.PI;
	}

	public function rotate(v:Vector4):Vector4
	{
		final ix = w * v.x + y * v.z - z * v.y;
		final iy = w * v.y + z * v.x - x * v.z;
		final iz = w * v.z + x * v.y - y * v.x;
		final iw = -x * v.x - y * v.y - z * v.z;
		return new Vector4(ix * w + iw * -x + iy * -z - iz * -y, iy * w + iw * -y + iz * -x - ix * -z, iz * w + iw * -z + ix * -y - iy * -x, v.w);
	}

	public static function slerp(a:Quaternion, b:Quaternion, t:Float):Quaternion
	{
		var bx = b.x, by = b.y, bz = b.z, bw = b.w;
		var cos = a.dot(b);
		if (cos < 0)
		{
			cos = -cos;
			bx = -bx;
			by = -by;
			bz = -bz;
			bw = -bw;
		}
		var ka:Float, kb:Float;
		if (cos > 0.9995)
		{
			ka = 1 - t;
			kb = t;
		}
		else
		{
			final angle = Math.acos(cos);
			final sin = Math.sin(angle);
			ka = Math.sin((1 - t) * angle) / sin;
			kb = Math.sin(t * angle) / sin;
		}
		return new Quaternion(a.x * ka + bx * kb, a.y * ka + by * kb, a.z * ka + bz * kb, a.w * ka + bw * kb).normalize();
	}

	public function toMatrix():Matrix4
	{
		final m = new Matrix4();
		final xx = x * x, yy = y * y, zz = z * z;
		final xy = x * y, xz = x * z, yz = y * z;
		final wx = w * x, wy = w * y, wz = w * z;
		m[0] = 1 - 2 * (yy + zz);
		m[1] = 2 * (xy + wz);
		m[2] = 2 * (xz - wy);
		m[3] = 0;
		m[4] = 2 * (xy - wz);
		m[5] = 1 - 2 * (xx + zz);
		m[6] = 2 * (yz + wx);
		m[7] = 0;
		m[8] = 2 * (xz + wy);
		m[9] = 2 * (yz - wx);
		m[10] = 1 - 2 * (xx + yy);
		m[11] = 0;
		m[12] = 0;
		m[13] = 0;
		m[14] = 0;
		m[15] = 1;
		return m;
	}

	public function clone():Quaternion
	{
		return new Quaternion(x, y, z, w);
	}

	public function equals(other:Quaternion, epsilon:Float = 0.000001):Bool
	{
		return Math.abs(dot(other)) > 1 - epsilon;
	}

	public function toString():String
	{
		return 'Quaternion($x, $y, $z, $w)';
	}

	function get_length():Float
	{
		return Math.sqrt(x * x + y * y + z * z + w * w);
	}
}
