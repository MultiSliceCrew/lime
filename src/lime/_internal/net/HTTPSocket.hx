package lime._internal.net;

#if sys
import haxe.io.Bytes;
import haxe.io.Eof;
import haxe.io.Error;
import sys.net.Host;
import sys.net.Socket;
#if target.threaded
import sys.thread.Mutex;
#end

@:noCompletion class HTTPSocket
{
	private static inline var MAX_IDLE:Int = 12;
	private static inline var IDLE_SECONDS:Float = 20;
	private static inline var BUFFER_SIZE:Int = 65536;

	private static var idle:Array<HTTPSocket> = [];
	#if target.threaded
	private static final mutex:Mutex = new Mutex();
	#end

	public var reused(default, null):Bool = false;

	private var key:String;
	private var socket:Socket;
	private var buffer:Bytes = Bytes.alloc(BUFFER_SIZE);
	private var position:Int = 0;
	private var end:Int = 0;
	private var released:Float = 0;
	private var closed:Bool = false;

	private function new(key:String)
	{
		this.key = key;
	}

	public static function open(address:HTTPAddress, timeout:Float, verify:Bool, reuse:Bool, created:HTTPSocket->Void):HTTPSocket
	{
		final key:String = address.origin + (verify ? "" : "#");
		if (reuse)
		{
			final kept:Null<HTTPSocket> = take(key);
			if (kept != null)
			{
				kept.reused = true;
				kept.socket.setTimeout(timeout);
				created(kept);
				return kept;
			}
		}

		final result = new HTTPSocket(key);
		result.connect(address, timeout, verify, created);
		return result;
	}

	public static function closeIdle():Void
	{
		lock();
		final all:Array<HTTPSocket> = idle;
		idle = [];
		unlock();
		for (socket in all) socket.close();
	}

	private static function take(key:String):Null<HTTPSocket>
	{
		final now:Float = Sys.time();
		var result:Null<HTTPSocket> = null;
		final old:Array<HTTPSocket> = [];

		lock();
		for (socket in idle.copy())
		{
			if (now - socket.released > IDLE_SECONDS)
			{
				idle.remove(socket);
				old.push(socket);
			}
			else if (socket.key == key) result = socket;
		}
		if (result != null) idle.remove(result);
		unlock();

		for (socket in old) socket.close();
		if (result != null && result.isStale())
		{
			result.close();
			return take(key);
		}
		return result;
	}

	private function isStale():Bool
	{
		if (end > position) return true;
		try
		{
			final ready = Socket.select([socket], [], [], 0);
			return ready.read.length > 0;
		}
		catch (_:Dynamic)
		{
			return true;
		}
	}

	private function connect(address:HTTPAddress, timeout:Float, verify:Bool, created:HTTPSocket->Void):Void
	{
		var name:String = address.host;
		if (StringTools.startsWith(name, "[") && StringTools.endsWith(name, "]")) name = name.substr(1, name.length - 2);
		final host = new Host(name);

		if (address.secure)
		{
			#if cpp
			final secure = new HTTPSecureSocket();
			#else
			final secure = new sys.ssl.Socket();
			#end
			secure.verifyCert = verify;
			secure.setHostname(name);
			socket = secure;
		}
		else
			socket = new Socket();

		created(this);
		if (timeout > 0) socket.setTimeout(timeout);
		try
		{
			socket.setFastSend(true);
		}
		catch (_:Dynamic) {}
		socket.connect(host, address.port);
	}

	public function write(bytes:Bytes, from:Int, length:Int):Void
	{
		while (length > 0)
		{
			final sent:Int = socket.output.writeBytes(bytes, from, length);
			if (sent <= 0) throw "The connection was closed";
			from += sent;
			length -= sent;
		}
	}

	public function readLine():String
	{
		final parts:Array<String> = [];
		var length:Int = 0;
		while (true)
		{
			for (index in position...end)
			{
				if (buffer.get(index) != "\n".code) continue;
				final last:Int = index > position && buffer.get(index - 1) == "\r".code ? index - 1 : index;
				parts.push(buffer.getString(position, last - position));
				position = index + 1;
				final line:String = parts.join("");
				return StringTools.endsWith(line, "\r") ? line.substr(0, line.length - 1) : line;
			}
			length += end - position;
			if (length > BUFFER_SIZE * 4) throw "The answer of the server has a line that is too long";
			if (end > position) parts.push(buffer.getString(position, end - position));
			position = end;
			if (!fill()) throw new Eof();
		}
	}

	public function read(sink:(bytes:Bytes, position:Int, length:Int) -> Void, limit:Float):Int
	{
		if (position == end && !fill()) return 0;
		final available:Int = end - position;
		final amount:Int = limit >= 0 && limit < available ? Std.int(limit) : available;
		sink(buffer, position, amount);
		position += amount;
		return amount;
	}

	private function fill():Bool
	{
		position = end = 0;
		try
		{
			end = socket.input.readBytes(buffer, 0, buffer.length);
		}
		catch (_:Eof)
		{
			end = 0;
		}
		return end > 0;
	}

	public function keep():Void
	{
		if (closed) return;
		if (end > position)
		{
			close();
			return;
		}
		released = Sys.time();
		lock();
		idle.push(this);
		final extra:Null<HTTPSocket> = idle.length > MAX_IDLE ? idle.shift() : null;
		unlock();
		if (extra != null) extra.close();
	}

	public function interrupt():Void
	{
		try
		{
			socket.shutdown(true, true);
		}
		catch (_:Dynamic) {}
	}

	public function close():Void
	{
		if (closed) return;
		closed = true;
		try
		{
			socket.close();
		}
		catch (_:Dynamic) {}
	}

	private static inline function lock():Void
	{
		#if target.threaded
		mutex.acquire();
		#end
	}

	private static inline function unlock():Void
	{
		#if target.threaded
		mutex.release();
		#end
	}
}

#if cpp
@:access(sys.net.Host)
private class HTTPSecureSocket extends sys.ssl.Socket
{
	private var seconds:Float = 0;

	override public function setTimeout(timeout:Float):Void
	{
		seconds = timeout;
		super.setTimeout(timeout);
	}

	override public function connect(host:Host, port:Int):Void
	{
		if (host.ipv6 == null)
		{
			super.connect(host, port);
			return;
		}

		cpp.NativeSocket.socket_close(__s);
		__s = cpp.NativeSocket.socket_new_ip(false, true);
		if (seconds > 0) super.setTimeout(seconds);
		conf = buildSSLConfig(false);
		ssl = cpp.NativeSsl.ssl_new(conf);
		handshakeDone = false;
		cpp.NativeSsl.ssl_set_socket(ssl, __s);
		cpp.NativeSsl.ssl_set_hostname(ssl, hostname);
		cpp.NativeSocket.socket_connect_ipv6(__s, host.ipv6, port);
		handshake();
	}
}
#end
#end
