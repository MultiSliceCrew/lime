package org.haxe.lime;


import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.os.Build;
import android.util.Log;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import org.json.JSONArray;
import org.json.JSONObject;


public class ExitReport {


	private static final String TAG = "LimeExitReport";
	private static final String PREFERENCES = "lime_exit_report";
	private static final int HISTORY = 8;
	private static final int MAX_FILES = 10;
	private static final int MAX_TRACE = 4 * 1024 * 1024;
	private static final int MAX_ANR_TEXT = 48 * 1024;

	private static Context context;
	private static String savedReport = "";


	public static void collect (Context appContext) {

		context = appContext.getApplicationContext ();
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return;

		try {

			Api30.save ();

		} catch (Throwable e) {

			Log.w (TAG, "Could not read how the application closed last time: " + e);

		}

	}


	public static String getHistory (int max) {

		if (context == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "[]";

		try {

			return Api30.toJSON (max);

		} catch (Throwable e) {

			return "[]";

		}

	}


	public static String getReport (String timestamp) {

		if (context == null || Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return "";

		try {

			return Api30.find (Long.parseLong (timestamp));

		} catch (Throwable e) {

			return "";

		}

	}


	public static String getSavedReport () {

		return savedReport;

	}


	public static String getFolder () {

		return context != null ? folder ().getAbsolutePath () : "";

	}


	public static void setFolder (String path) {

		if (context == null) return;

		SharedPreferences.Editor editor = preferences ().edit ();
		if (path == null || path.length () == 0) editor.remove ("folder"); else editor.putString ("folder", path);
		editor.apply ();

	}


	private static SharedPreferences preferences () {

		return context.getSharedPreferences (PREFERENCES, Context.MODE_PRIVATE);

	}


	private static File folder () {

		String path = preferences ().getString ("folder", null);
		if (path != null) return new File (path);

		File files = context.getExternalFilesDir (null);
		return new File (files != null ? files : context.getFilesDir (), "crashes");

	}


	private static File write (String name, String text) {

		File external = context.getExternalFilesDir (null);
		File[] folders = { folder (), new File (external != null ? external : context.getFilesDir (), "crashes") };

		for (File folder : folders) {

			try {

				folder.mkdirs ();
				File file = new File (folder, name);
				FileOutputStream output = new FileOutputStream (file);

				try {

					output.write (text.getBytes ("UTF-8"));

				} finally {

					output.close ();

				}

				clean (folder);
				return file;

			} catch (Exception e) {

				Log.w (TAG, "Could not write to " + folder + ": " + e);

			}

		}

		return null;

	}


	private static void clean (File folder) {

		String[] names = folder.list ();
		if (names == null) return;

		List<String> reports = new ArrayList<String> ();

		for (String name : names) {

			if (name.startsWith ("android-") && name.endsWith (".log")) reports.add (name);

		}

		String[] sorted = reports.toArray (new String[0]);
		Arrays.sort (sorted);

		for (int i = 0; i < sorted.length - MAX_FILES; i++) {

			new File (folder, sorted[i]).delete ();

		}

	}


	private static byte[] read (InputStream input, int limit) throws Exception {

		ByteArrayOutputStream output = new ByteArrayOutputStream ();
		byte[] buffer = new byte[16384];
		int count;

		while (output.size () < limit && (count = input.read (buffer)) > 0) {

			output.write (buffer, 0, count);

		}

		return output.toByteArray ();

	}


	private static class Api30 {


		private static List<ApplicationExitInfo> list (int max) {

			ActivityManager manager = (ActivityManager)context.getSystemService (Context.ACTIVITY_SERVICE);
			List<ApplicationExitInfo> result = new ArrayList<ApplicationExitInfo> ();
			if (manager == null) return result;

			for (ApplicationExitInfo info : manager.getHistoricalProcessExitReasons (null, 0, 0)) {

				if (!context.getPackageName ().equals (info.getProcessName ())) continue;
				result.add (info);
				if (result.size () >= max) break;

			}

			return result;

		}


		private static boolean isFailure (ApplicationExitInfo info) {

			switch (info.getReason ()) {

				case ApplicationExitInfo.REASON_CRASH:
				case ApplicationExitInfo.REASON_CRASH_NATIVE:
				case ApplicationExitInfo.REASON_ANR:
				case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE:
				case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE:
					return true;

				case ApplicationExitInfo.REASON_SIGNALED:
					return info.getStatus () != 9 && info.getStatus () != 15;

				default:
					return false;

			}

		}


		private static void save () {

			List<ApplicationExitInfo> list = list (1);
			if (list.isEmpty ()) return;

			ApplicationExitInfo info = list.get (0);
			long timestamp = info.getTimestamp ();
			if (timestamp <= preferences ().getLong ("last", 0)) return;

			preferences ().edit ().putLong ("last", timestamp).commit ();
			if (!isFailure (info)) return;

			String name = "android-" + new SimpleDateFormat ("yyyy-MM-dd-HH-mm-ss", Locale.US).format (new Date (timestamp)) + ".log";
			File file = write (name, describe (info));
			if (file != null) savedReport = file.getAbsolutePath ();

		}


		private static String find (long timestamp) {

			for (ApplicationExitInfo info : list (HISTORY)) {

				if (info.getTimestamp () == timestamp) return describe (info);

			}

			return "";

		}


		private static String toJSON (int max) throws Exception {

			JSONArray result = new JSONArray ();

			for (ApplicationExitInfo info : list (Math.max (1, Math.min (max, HISTORY)))) {

				JSONObject item = new JSONObject ();
				item.put ("reason", info.getReason ());
				item.put ("description", info.getDescription () != null ? info.getDescription () : "");
				item.put ("timestamp", String.valueOf (info.getTimestamp ()));
				item.put ("status", info.getStatus ());
				item.put ("foreground", info.getImportance () <= ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND_SERVICE);
				item.put ("memory", info.getPss () * 1024.0);
				item.put ("failed", isFailure (info));
				result.put (item);

			}

			return result.toString ();

		}


		private static String getReasonName (int reason) {

			switch (reason) {

				case ApplicationExitInfo.REASON_EXIT_SELF: return "The application closed itself";
				case ApplicationExitInfo.REASON_SIGNALED: return "Stopped by a signal";
				case ApplicationExitInfo.REASON_LOW_MEMORY: return "The system closed it to free memory";
				case ApplicationExitInfo.REASON_CRASH: return "Crash in Java or Kotlin code";
				case ApplicationExitInfo.REASON_CRASH_NATIVE: return "Crash in native code";
				case ApplicationExitInfo.REASON_ANR: return "The application stopped responding";
				case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE: return "The application could not start";
				case ApplicationExitInfo.REASON_PERMISSION_CHANGE: return "A permission changed";
				case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE: return "The application used too many resources";
				case ApplicationExitInfo.REASON_USER_REQUESTED: return "Closed by the user";
				case ApplicationExitInfo.REASON_USER_STOPPED: return "The user was stopped";
				case ApplicationExitInfo.REASON_DEPENDENCY_DIED: return "Something it depended on closed";
				case ApplicationExitInfo.REASON_OTHER: return "Closed by the system";
				default: return "Unknown reason (" + reason + ")";

			}

		}


		private static String describe (ApplicationExitInfo info) {

			StringBuilder text = new StringBuilder ();
			text.append (getReasonName (info.getReason ())).append ('\n');
			text.append ("Date: ").append (new SimpleDateFormat ("yyyy-MM-dd HH:mm:ss Z", Locale.US).format (new Date (info.getTimestamp ()))).append ('\n');

			try {

				PackageInfo info2 = context.getPackageManager ().getPackageInfo (context.getPackageName (), 0);
				text.append ("Application: ").append (context.getPackageName ()).append (' ').append (info2.versionName).append (" (").append (info2.getLongVersionCode ()).append (")\n");

			} catch (Exception e) {}

			text.append ("Device: ").append (Build.MANUFACTURER).append (' ').append (Build.MODEL).append (", Android ").append (Build.VERSION.RELEASE);
			text.append (" (API ").append (Build.VERSION.SDK_INT).append (")\n");
			text.append ("Memory: ").append (info.getPss () / 1024).append (" MB, status ").append (info.getStatus ()).append ('\n');
			if (info.getDescription () != null) text.append ("Description: ").append (info.getDescription ()).append ('\n');

			try {

				InputStream input = info.getTraceInputStream ();

				if (input != null) {

					try {

						if (info.getReason () == ApplicationExitInfo.REASON_CRASH_NATIVE) {

							text.append ('\n').append (new Tombstone (read (input, MAX_TRACE)));

						} else {

							text.append ('\n').append (new String (read (input, MAX_ANR_TEXT), "UTF-8")).append ('\n');

						}

					} finally {

						input.close ();

					}

				}

			} catch (Throwable e) {

				text.append ("The trace could not be read: ").append (e).append ('\n');

			}

			return text.toString ();

		}


	}


	static class Tombstone {


		private static final int MAX_LOGS = 80;

		private final StringBuilder text = new StringBuilder ();
		private final StringBuilder crashed = new StringBuilder ();
		private final StringBuilder others = new StringBuilder ();
		private final List<String> logs = new ArrayList<String> ();
		private long thread;


		Tombstone (byte[] data) {

			Reader first = new Reader (data, 0, data.length);

			while (first.next ()) {

				if (first.field == 6) thread = first.number;

			}

			Reader reader = new Reader (data, 0, data.length);

			while (reader.next ()) {

				switch (reader.field) {

					case 10: readSignal (reader.message ()); break;
					case 14: if (reader.string ().length () > 0) text.append ("Message: ").append (reader.string ()).append ('\n'); break;
					case 15: readCause (reader.message ()); break;
					case 16: readThreadEntry (reader.message ()); break;
					case 18: readLogs (reader.message ()); break;
					case 20: text.append ("Running for: ").append (reader.number).append (" s\n"); break;
					case 22: text.append ("Page size: ").append (reader.number).append (" bytes\n"); break;
					default: break;

				}

			}

		}


		@Override public String toString () {

			StringBuilder result = new StringBuilder (text);
			result.append (crashed);

			if (!logs.isEmpty ()) {

				result.append ("\nLast messages:\n");
				for (int i = Math.max (0, logs.size () - MAX_LOGS); i < logs.size (); i++) result.append (logs.get (i)).append ('\n');

			}

			if (others.length () > 0) result.append ("\nOther threads:\n").append (others);
			return result.toString ();

		}


		private void readSignal (Reader reader) {

			String name = "", code = "";
			long address = 0;
			boolean hasAddress = false;

			while (reader.next ()) {

				switch (reader.field) {

					case 2: name = reader.string (); break;
					case 4: code = reader.string (); break;
					case 8: hasAddress = reader.number != 0; break;
					case 9: address = reader.number; break;
					default: break;

				}

			}

			text.append ("Signal: ").append (name).append (" (").append (code).append (")");
			if (hasAddress) text.append (" at address 0x").append (Long.toHexString (address));
			text.append ('\n');

		}


		private void readCause (Reader reader) {

			while (reader.next ()) {

				if (reader.field == 1) text.append ("Cause: ").append (reader.string ()).append ('\n');

			}

		}


		private void readThreadEntry (Reader reader) {

			while (reader.next ()) {

				if (reader.field == 2) readThread (reader.message ());

			}

		}


		private void readThread (Reader reader) {

			long id = 0;
			int frames = 0;
			String name = "";
			StringBuilder registers = new StringBuilder ();
			StringBuilder stack = new StringBuilder ();

			while (reader.next ()) {

				switch (reader.field) {

					case 1: id = reader.number; break;
					case 2: name = reader.string (); break;
					case 3: readRegister (reader.message (), registers); break;
					case 4: if (frames < 64) readFrame (reader.message (), frames, stack); frames++; break;
					case 7: stack.append ("  ").append (reader.string ()).append ('\n'); break;
					default: break;

				}

			}

			if (id == thread) {

				crashed.append ("\nThread ").append (name).append (" (").append (id).append (")\n").append (stack);
				if (registers.length () > 0) crashed.append ("\nRegisters:").append (registers).append ('\n');

			} else if (others.length () < 32768) {

				others.append (name).append (" (").append (id).append (")\n").append (stack);

			}

		}


		private void readRegister (Reader reader, StringBuilder output) {

			String name = "";
			long value = 0;

			while (reader.next ()) {

				if (reader.field == 1) name = reader.string ();
				else if (reader.field == 2) value = reader.number;

			}

			output.append (' ').append (name).append ('=').append (Long.toHexString (value));

		}


		private void readFrame (Reader reader, int index, StringBuilder output) {

			long pc = 0, offset = 0;
			String function = "", file = "", build = "";

			while (reader.next ()) {

				switch (reader.field) {

					case 1: pc = reader.number; break;
					case 4: function = reader.string (); break;
					case 5: offset = reader.number; break;
					case 6: file = reader.string (); break;
					case 8: build = reader.string (); break;
					default: break;

				}

			}

			output.append (String.format (Locale.US, "  #%02d pc %016x  %s", index, pc, file.substring (file.lastIndexOf ('/') + 1)));
			if (function.length () > 0) output.append (" (").append (function).append ('+').append (offset).append (')');
			if (build.length () > 0) output.append (" [").append (build).append (']');
			output.append ('\n');

		}


		private void readLogs (Reader reader) {

			while (reader.next ()) {

				if (reader.field != 2) continue;

				Reader log = reader.message ();
				String time = "", tag = "", message = "";

				while (log.next ()) {

					switch (log.field) {

						case 1: time = log.string (); break;
						case 5: tag = log.string (); break;
						case 6: message = log.string (); break;
						default: break;

					}

				}

				logs.add ("  " + time + " " + tag + ": " + message);

			}

		}


	}


	private static class Reader {


		int field;
		long number;

		private final byte[] data;
		private final int end;
		private int position;
		private int start;
		private int length;


		Reader (byte[] data, int start, int end) {

			this.data = data;
			this.position = start;
			this.end = end;

		}


		boolean next () {

			while (position < end) {

				long key = varint ();
				field = (int)(key >>> 3);
				number = 0;
				start = position;
				length = 0;

				switch ((int)(key & 7)) {

					case 0:
						number = varint ();
						return true;

					case 1:
						number = fixed (8);
						return true;

					case 2:
						long size = varint ();
						if (size < 0 || size > end - position) return false;
						start = position;
						length = (int)size;
						position += length;
						return true;

					case 5:
						number = fixed (4);
						return true;

					default:
						return false;

				}

			}

			return false;

		}


		Reader message () {

			return new Reader (data, start, start + length);

		}


		String string () {

			try {

				return new String (data, start, length, "UTF-8");

			} catch (Exception e) {

				return "";

			}

		}


		private long fixed (int size) {

			long value = 0;
			for (int i = 0; i < size && position < end; i++) value |= (data[position++] & 0xFFL) << (i * 8);
			return value;

		}


		private long varint () {

			long value = 0;

			for (int shift = 0; shift < 64 && position < end; shift += 7) {

				byte current = data[position++];
				value |= (current & 0x7FL) << shift;
				if (current >= 0) break;

			}

			return value;

		}


	}


}
