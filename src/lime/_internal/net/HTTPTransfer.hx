package lime._internal.net;

#if sys
import haxe.io.Bytes;
import haxe.io.BytesOutput;
import haxe.io.Eof;
import haxe.io.Error;
import lime.net.HTTPRequestHeader;

@:noCompletion class HTTPTransfer
{
	public static inline var MAX_REDIRECTS:Int = 20;

	private static inline var PIECE:Int = 32768;

	private static final REDIRECTS:Array<Int> = [301, 302, 303, 307, 308];
	private static final REPEATABLE:Array<String> = ["GET", "HEAD", "OPTIONS"];

	public var url:String;
	public var method:String = "GET";
	public var headers:Array<HTTPRequestHeader> = [];
	public var body:Null<Bytes> = null;
	public var timeout:Int = 30000;
	public var followRedirects:Bool = true;
	public var maxRedirects:Int = MAX_REDIRECTS;
	public var verifyCertificates:Bool = true;
	public var manageCookies:Bool = false;

	public var status(default, null):Int = 0;
	public var responseHeaders(default, null):Array<HTTPRequestHeader> = [];
	public var expected(default, null):Float = -1;
	public var received(default, null):Float = 0;
	public var canceled(default, null):Bool = false;

	public var onHeaders:Null<Void->Void> = null;
	public var onData:Null<(bytes:Bytes, position:Int, length:Int) -> Void> = null;

	private var socket:Null<HTTPSocket> = null;

	public function new(url:String)
	{
		this.url = url;
	}

	public function cancel():Void
	{
		canceled = true;
		final current:Null<HTTPSocket> = socket;
		if (current != null) current.interrupt();
	}

	public function header(name:String):Null<String>
	{
		return find(responseHeaders, name);
	}

	public function run():Void
	{
		try
		{
			transfer();
		}
		catch (e:Error)
		{
			fail(canceled ? "Cancelled" : (e == Blocked ? "Timeout" : describe(e)));
		}
		catch (_:Eof)
		{
			fail(canceled ? "Cancelled" : "The connection was closed before the end");
		}
		catch (e:Dynamic)
		{
			fail(canceled ? "Cancelled" : Std.string(e));
		}
	}

	private function fail(message:String):Void
	{
		drop();
		throw message;
	}

	private static function describe(error:Error):String
	{
		return switch (error)
		{
			case Custom(e): Std.string(e);
			default: Std.string(error);
		}
	}

	private function transfer():Void
	{
		var redirects:Int = 0;
		var trusted:Bool = true;
		final first:String = HTTPAddress.parse(url).origin;

		while (true)
		{
			final address:HTTPAddress = HTTPAddress.parse(url);
			trusted = trusted && address.origin == first;
			exchange(address, trusted);

			final location:Null<String> = followRedirects && REDIRECTS.indexOf(status) >= 0 ? header("Location") : null;
			if (location == null)
			{
				if (onHeaders != null) onHeaders();
				readBody(onData);
				finish();
				return;
			}

			if (++redirects > maxRedirects) throw "Too many redirects";
			readBody(null);
			finish();
			url = HTTPAddress.resolve(url, location);
			if ((status == 303 && method != "HEAD") || ((status == 301 || status == 302) && method == "POST"))
			{
				method = "GET";
				body = null;
			}
		}
	}

	private function exchange(address:HTTPAddress, trusted:Bool):Void
	{
		final repeatable:Bool = REPEATABLE.indexOf(method) >= 0;
		final request:Bytes = Bytes.ofString(compose(address, trusted));
		var reuse:Bool = repeatable;
		while (true)
		{
			check();
			status = 0;
			var answered:Bool = false;
			final current:HTTPSocket = HTTPSocket.open(address, timeout / 1000, verifyCertificates, reuse, value ->
			{
				socket = value;
				check();
			});
			try
			{
				current.write(request, 0, request.length);
				if (body != null) send(current, body);
				var line:String = current.readLine();
				answered = true;
				readHead(address, current, line);
				return;
			}
			catch (e:Dynamic)
			{
				if (canceled || answered || !current.reused) throw e;
				drop();
				reuse = false;
			}
		}
	}

	private function send(current:HTTPSocket, data:Bytes):Void
	{
		var position:Int = 0;
		while (position < data.length)
		{
			check();
			final length:Int = Std.int(Math.min(PIECE, data.length - position));
			current.write(data, position, length);
			position += length;
		}
	}

	private function compose(address:HTTPAddress, trusted:Bool):String
	{
		final result = new StringBuf();
		result.add(method + " " + address.path + " HTTP/1.1\r\n");
		if (find(headers, "Host") == null) result.add("Host: " + address.authority + "\r\n");

		var cookies:Null<String> = manageCookies ? HTTPCookies.header(address) : null;
		for (header in headers)
		{
			final name:String = clean(header.name);
			final value:String = clean(header.value);
			switch (name.toLowerCase())
			{
				case "content-length", "transfer-encoding", "connection":
					continue;
				case "content-type":
					if (body == null) continue;
				case "authorization":
					if (!trusted) continue;
				case "cookie":
					if (trusted) cookies = cookies == null ? value : value + "; " + cookies;
					continue;
				default:
			}
			result.add(name + ": " + value + "\r\n");
		}

		if (cookies != null) result.add("Cookie: " + cookies + "\r\n");
		if (trusted && address.user != null && find(headers, "Authorization") == null)
			result.add("Authorization: Basic " + haxe.crypto.Base64.encode(Bytes.ofString(address.user)) + "\r\n");
		if (find(headers, "Accept") == null) result.add("Accept: */*\r\n");
		if (body != null || method == "POST" || method == "PUT") result.add("Content-Length: " + (body == null ? 0 : body.length) + "\r\n");
		result.add("Connection: keep-alive\r\n\r\n");
		return result.toString();
	}

	private static function clean(text:String):String
	{
		return ~/[\r\n]+/g.replace(text == null ? "" : text, " ");
	}

	private function readHead(address:HTTPAddress, current:HTTPSocket, line:String):Void
	{
		while (true)
		{
			final expression = ~/^HTTP\/1\.[0-9] +([0-9]{3})/;
			if (!expression.match(line)) throw "The server did not answer with HTTP";
			status = Std.parseInt(expression.matched(1));
			responseHeaders = [];
			while (true)
			{
				final text:String = current.readLine();
				if (text.length == 0) break;
				final last:Null<HTTPRequestHeader> = responseHeaders[responseHeaders.length - 1];
				if (last != null && (text.charAt(0) == " " || text.charAt(0) == "\t"))
				{
					last.value += " " + StringTools.trim(text);
					continue;
				}
				final colon:Int = text.indexOf(":");
				if (colon <= 0) continue;
				responseHeaders.push(new HTTPRequestHeader(StringTools.trim(text.substr(0, colon)), StringTools.trim(text.substr(colon + 1))));
			}
			if (status >= 200 || status == 101) break;
			line = current.readLine();
		}

		keepsOpen = !StringTools.startsWith(line, "HTTP/1.0");
		final connection:Null<String> = header("Connection");
		if (connection != null)
		{
			final lower:String = connection.toLowerCase();
			if (lower.indexOf("close") >= 0) keepsOpen = false;
			else if (lower.indexOf("keep-alive") >= 0) keepsOpen = true;
		}

		if (manageCookies)
			for (header in responseHeaders)
				if (header.name.toLowerCase() == "set-cookie") HTTPCookies.store(address, header.value);
	}

	private var keepsOpen:Bool = false;

	private function readBody(sink:Null<(bytes:Bytes, position:Int, length:Int) -> Void>):Void
	{
		received = 0;
		expected = -1;
		if (method == "HEAD" || status == 204 || status == 304 || status < 200)
		{
			expected = 0;
			return;
		}

		final give = (bytes:Bytes, position:Int, length:Int) ->
		{
			check();
			received += length;
			if (sink != null) sink(bytes, position, length);
		};

		final encoding:Null<String> = header("Transfer-Encoding");
		if (encoding != null && encoding.toLowerCase().indexOf("chunked") >= 0)
		{
			readChunks(give);
			return;
		}

		final length:Null<String> = header("Content-Length");
		final size:Float = length == null ? Math.NaN : Std.parseFloat(length);
		if (Math.isNaN(size) || size < 0)
		{
			keepsOpen = false;
			while (current().read(give, -1) > 0) {}
			check();
			return;
		}
		expected = size;
		readExactly(give, size);
	}

	private function readChunks(give:(bytes:Bytes, position:Int, length:Int) -> Void):Void
	{
		while (true)
		{
			final line:String = StringTools.trim(current().readLine().split(";")[0]);
			if (!~/^[0-9a-f]{1,13}$/i.match(line)) throw "The server sent a damaged answer";
			var size:Float = 0;
			for (index in 0...line.length) size = size * 16 + Std.parseInt("0x" + line.charAt(index));
			if (size == 0) break;
			readExactly(give, size);
			if (current().readLine().length > 0) throw "The server sent a damaged answer";
		}
		while (current().readLine().length > 0) {}
	}

	private function readExactly(give:(bytes:Bytes, position:Int, length:Int) -> Void, size:Float):Void
	{
		while (size > 0)
		{
			final amount:Int = current().read(give, size);
			if (amount == 0) throw new Eof();
			size -= amount;
		}
	}

	private inline function current():HTTPSocket
	{
		return cast socket;
	}

	private function check():Void
	{
		if (canceled) throw "Cancelled";
	}

	private function finish():Void
	{
		final done:Null<HTTPSocket> = socket;
		socket = null;
		if (done == null) return;
		if (keepsOpen && !canceled) done.keep();
		else
			done.close();
	}

	private function drop():Void
	{
		final dropped:Null<HTTPSocket> = socket;
		socket = null;
		if (dropped != null) dropped.close();
	}

	private static function find(headers:Array<HTTPRequestHeader>, name:String):Null<String>
	{
		final lower:String = name.toLowerCase();
		for (header in headers)
			if (header.name != null && header.name.toLowerCase() == lower) return header.value;
		return null;
	}
}
#end
