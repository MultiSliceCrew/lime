#pragma once

#include <system/CFFI.h>

namespace lime
{

	enum ConnectionType
	{
		CONNECTION_UNKNOWN = -1,
		CONNECTION_NONE = 0,
		CONNECTION_WIFI = 1,
		CONNECTION_CELLULAR = 2,
		CONNECTION_ETHERNET = 3,
		CONNECTION_VPN = 4,
		CONNECTION_BLUETOOTH = 5,
		CONNECTION_OTHER = 6
	};

	class Connectivity
	{
	  public:
		static int GetType();
		static value GetInterfaces();
	};

} // namespace lime
