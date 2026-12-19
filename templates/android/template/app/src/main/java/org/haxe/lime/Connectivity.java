package org.haxe.lime;


import android.Manifest;
import android.content.Context;
import android.content.pm.PackageManager;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.net.NetworkInfo;
import android.os.Build;


public class Connectivity {


	public static final int UNKNOWN = -1;
	public static final int NONE = 0;
	public static final int WIFI = 1;
	public static final int CELLULAR = 2;
	public static final int ETHERNET = 3;
	public static final int VPN = 4;
	public static final int BLUETOOTH = 5;
	public static final int OTHER = 6;

	private static ConnectivityManager.NetworkCallback callback;
	private static volatile int version = 0;


	private static ConnectivityManager manager () {

		Context context = GameActivity.instance;
		if (context == null) return null;

		if (context.checkCallingOrSelfPermission (Manifest.permission.ACCESS_NETWORK_STATE) != PackageManager.PERMISSION_GRANTED) return null;

		try {

			return (ConnectivityManager) context.getSystemService (Context.CONNECTIVITY_SERVICE);

		} catch (Throwable e) {

			return null;

		}

	}


	public static boolean isSupported () {

		return manager () != null;

	}


	public static int getType () {

		ConnectivityManager cm = manager ();
		if (cm == null) return UNKNOWN;

		try {

			if (Build.VERSION.SDK_INT >= 23) {

				Network network = cm.getActiveNetwork ();
				if (network == null) return NONE;

				NetworkCapabilities caps = cm.getNetworkCapabilities (network);
				if (caps == null) return NONE;

				if (caps.hasTransport (NetworkCapabilities.TRANSPORT_VPN)) return VPN;
				if (caps.hasTransport (NetworkCapabilities.TRANSPORT_WIFI)) return WIFI;
				if (caps.hasTransport (NetworkCapabilities.TRANSPORT_CELLULAR)) return CELLULAR;
				if (caps.hasTransport (NetworkCapabilities.TRANSPORT_ETHERNET)) return ETHERNET;
				if (caps.hasTransport (NetworkCapabilities.TRANSPORT_BLUETOOTH)) return BLUETOOTH;
				return OTHER;

			}

			NetworkInfo info = cm.getActiveNetworkInfo ();
			if (info == null || !info.isConnected ()) return NONE;

			switch (info.getType ()) {

				case ConnectivityManager.TYPE_WIFI: return WIFI;
				case ConnectivityManager.TYPE_MOBILE: return CELLULAR;
				case ConnectivityManager.TYPE_ETHERNET: return ETHERNET;
				case ConnectivityManager.TYPE_VPN: return VPN;
				case ConnectivityManager.TYPE_BLUETOOTH: return BLUETOOTH;
				default: return OTHER;

			}

		} catch (Throwable e) {

			return UNKNOWN;

		}

	}


	public static boolean isOnline () {

		ConnectivityManager cm = manager ();
		if (cm == null) return true;

		try {

			if (Build.VERSION.SDK_INT >= 23) {

				Network network = cm.getActiveNetwork ();
				if (network == null) return false;

				NetworkCapabilities caps = cm.getNetworkCapabilities (network);
				return caps != null && caps.hasCapability (NetworkCapabilities.NET_CAPABILITY_INTERNET) && caps.hasCapability (NetworkCapabilities.NET_CAPABILITY_VALIDATED);

			}

			NetworkInfo info = cm.getActiveNetworkInfo ();
			return info != null && info.isConnected ();

		} catch (Throwable e) {

			return true;

		}

	}


	public static boolean isMetered () {

		ConnectivityManager cm = manager ();
		if (cm == null) return false;

		try {

			return cm.isActiveNetworkMetered ();

		} catch (Throwable e) {

			return false;

		}

	}


	public static int getDownstreamKbps () {

		ConnectivityManager cm = manager ();
		if (cm == null || Build.VERSION.SDK_INT < 23) return -1;

		try {

			Network network = cm.getActiveNetwork ();
			if (network == null) return 0;

			NetworkCapabilities caps = cm.getNetworkCapabilities (network);
			return caps == null ? 0 : caps.getLinkDownstreamBandwidthKbps ();

		} catch (Throwable e) {

			return -1;

		}

	}


	public static int getVersion () {

		return version;

	}


	public static boolean startMonitoring () {

		if (callback != null) return true;

		ConnectivityManager cm = manager ();
		if (cm == null || Build.VERSION.SDK_INT < 24) return false;

		try {

			callback = new ConnectivityManager.NetworkCallback () {

				@Override public void onAvailable (Network network) { version++; }
				@Override public void onLost (Network network) { version++; }
				@Override public void onCapabilitiesChanged (Network network, NetworkCapabilities caps) { version++; }

			};

			cm.registerDefaultNetworkCallback (callback);
			return true;

		} catch (Throwable e) {

			callback = null;
			return false;

		}

	}


	public static void stopMonitoring () {

		if (callback == null) return;

		ConnectivityManager cm = manager ();

		try {

			if (cm != null) cm.unregisterNetworkCallback (callback);

		} catch (Throwable e) {}

		callback = null;

	}


}
