package lime.system;

enum abstract ExitReason(Int) from Int to Int
{
	var UNKNOWN = 0;
	var EXIT = 1;
	var SIGNAL = 2;
	var LOW_MEMORY = 3;
	var CRASH = 4;
	var NATIVE_CRASH = 5;
	var NOT_RESPONDING = 6;
	var FAILED_TO_START = 7;
	var PERMISSION_CHANGE = 8;
	var TOO_MANY_RESOURCES = 9;
	var USER_REQUEST = 10;
	var USER_STOPPED = 11;
	var DEPENDENCY_CLOSED = 12;
	var OTHER = 13;
	var FROZEN = 14;
	var PACKAGE_CHANGE = 15;
	var PACKAGE_UPDATE = 16;

	public function toString():String
	{
		return switch ((this : ExitReason))
		{
			case EXIT: "The application closed itself";
			case SIGNAL: "Stopped by a signal";
			case LOW_MEMORY: "The system closed it to free memory";
			case CRASH: "Crash in Java or Kotlin code";
			case NATIVE_CRASH: "Crash in native code";
			case NOT_RESPONDING: "The application stopped responding";
			case FAILED_TO_START: "The application could not start";
			case PERMISSION_CHANGE: "A permission changed";
			case TOO_MANY_RESOURCES: "The application used too many resources";
			case USER_REQUEST: "Closed by the user";
			case USER_STOPPED: "The user was stopped";
			case DEPENDENCY_CLOSED: "Something it depended on closed";
			case OTHER: "Closed by the system";
			case FROZEN: "Closed while it was frozen";
			case PACKAGE_CHANGE: "The application was changed";
			case PACKAGE_UPDATE: "The application was updated";
			default: "Unknown reason";
		}
	}
}
