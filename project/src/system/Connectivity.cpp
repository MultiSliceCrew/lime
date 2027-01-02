#include <system/Connectivity.h>

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#if defined(HX_WINDOWS)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <winsock2.h>
#include <ws2ipdef.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>
#include <atomic>
#include <thread>
#define LIME_CONNECTIVITY
#elif defined(HX_MACOS) || defined(IPHONE) || defined(HX_LINUX) || defined(ANDROID)
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <unistd.h>
#define LIME_CONNECTIVITY
#if defined(HX_MACOS) && defined(__has_include)
#if __has_include(<net/if_media.h>)
#include <net/if_media.h>
#include <sys/ioctl.h>
#include <sys/sockio.h>
#define LIME_IF_MEDIA
#endif
#endif
#if defined(ANDROID)
#include <dlfcn.h>
#endif
#endif

namespace lime
{

#ifdef LIME_CONNECTIVITY

	struct InterfaceAddress
	{
		std::string address;
		std::string broadcast;
		int prefix = 0;
		int version = 4;
		bool local = false;
	};

	struct Interface
	{
		std::string name;
		std::string label;
		int type = CONNECTION_OTHER;
		int mtu = 0;
		bool active = false;
		bool loopback = false;
		bool gateway = false;
		bool simulated = false;
		unsigned int metric = 0;
		std::vector<InterfaceAddress> addresses;

		bool Reachable() const
		{
			if (!active || loopback)
				return false;

			for (const InterfaceAddress &address : addresses)
			{
				if (!address.local)
					return true;
			}

			return false;
		}
	};

	static bool StartsWith(const std::string &text, const char *start)
	{
		return text.compare(0, strlen(start), start) == 0;
	}

	static bool IsLinkLocal(const sockaddr *address)
	{
		if (address->sa_family == AF_INET)
		{
			const uint8_t *bytes = (const uint8_t *)&((const sockaddr_in *)address)->sin_addr;
			return bytes[0] == 169 && bytes[1] == 254;
		}

		const uint8_t *bytes = (const uint8_t *)&((const sockaddr_in6 *)address)->sin6_addr;
		return bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80;
	}

	static std::string AddressText(const sockaddr *address)
	{
		char text[64] = {0};

		if (address->sa_family == AF_INET)
			inet_ntop(AF_INET, (void *)&((const sockaddr_in *)address)->sin_addr, text, sizeof(text));
		else if (address->sa_family == AF_INET6)
			inet_ntop(AF_INET6, (void *)&((const sockaddr_in6 *)address)->sin6_addr, text, sizeof(text));

		return text;
	}

#if defined(HX_WINDOWS)

	typedef ULONG(WINAPI *GetAdaptersAddressesFunction)(ULONG, ULONG, PVOID, PIP_ADAPTER_ADDRESSES, PULONG);

	static std::string Narrow(const wchar_t *text)
	{
		if (!text)
			return "";

		int length = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);

		if (length <= 1)
			return "";

		std::string result(length - 1, '\0');
		WideCharToMultiByte(CP_UTF8, 0, text, -1, &result[0], length, nullptr, nullptr);
		return result;
	}

	static std::vector<Interface> ReadInterfaces(bool)
	{
		std::vector<Interface> result;

		static GetAdaptersAddressesFunction getAdapters = []() -> GetAdaptersAddressesFunction
		{
			HMODULE module = LoadLibraryA("iphlpapi.dll");
			return module ? (GetAdaptersAddressesFunction)(void *)GetProcAddress(module, "GetAdaptersAddresses") : nullptr;
		}();

		if (!getAdapters)
			return result;

		ULONG size = 16384;
		std::vector<uint8_t> buffer;
		ULONG status = ERROR_BUFFER_OVERFLOW;

		for (int attempt = 0; attempt < 4 && status == ERROR_BUFFER_OVERFLOW; ++attempt)
		{
			buffer.resize(size);
			status = getAdapters(AF_UNSPEC, GAA_FLAG_INCLUDE_GATEWAYS | GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER, nullptr, (PIP_ADAPTER_ADDRESSES)buffer.data(), &size);
		}

		if (status != NO_ERROR)
			return result;

		for (PIP_ADAPTER_ADDRESSES adapter = (PIP_ADAPTER_ADDRESSES)buffer.data(); adapter; adapter = adapter->Next)
		{
			Interface entry;
			entry.name = adapter->AdapterName ? adapter->AdapterName : "";
			entry.label = Narrow(adapter->FriendlyName);
			entry.mtu = adapter->Mtu == 0xFFFFFFFF ? 0 : (int)adapter->Mtu;
			entry.active = adapter->OperStatus == IfOperStatusUp;
			entry.loopback = adapter->IfType == IF_TYPE_SOFTWARE_LOOPBACK;
			entry.gateway = adapter->FirstGatewayAddress != nullptr;
			entry.metric = adapter->Ipv4Metric;

			std::string description = Narrow(adapter->Description);
			entry.simulated = description.find("Virtual") != std::string::npos || description.find("VMware") != std::string::npos || description.find("Hyper-V") != std::string::npos;

			switch (adapter->IfType)
			{
				case IF_TYPE_IEEE80211:
					entry.type = CONNECTION_WIFI;
					break;
				case 243:
				case 244:
					entry.type = CONNECTION_CELLULAR;
					break;
				case IF_TYPE_PPP:
				case IF_TYPE_TUNNEL:
				case 53:
					entry.type = CONNECTION_VPN;
					break;
				case IF_TYPE_ETHERNET_CSMACD:
					entry.type = description.find("Bluetooth") != std::string::npos ? CONNECTION_BLUETOOTH : CONNECTION_ETHERNET;
					break;
				default:
					break;
			}

			for (PIP_ADAPTER_UNICAST_ADDRESS unicast = adapter->FirstUnicastAddress; unicast; unicast = unicast->Next)
			{
				const sockaddr *address = unicast->Address.lpSockaddr;

				if (!address || (address->sa_family != AF_INET && address->sa_family != AF_INET6))
					continue;

				InterfaceAddress item;
				item.version = address->sa_family == AF_INET ? 4 : 6;
				item.address = AddressText(address);
				item.prefix = unicast->OnLinkPrefixLength;
				item.local = IsLinkLocal(address);

				if (item.version == 4)
				{
					uint32_t mask = item.prefix <= 0 ? 0 : 0xFFFFFFFFu << (32 - std::min(32, item.prefix));
					sockaddr_in broadcast = *(const sockaddr_in *)address;
					broadcast.sin_addr.s_addr |= htonl(~mask);
					item.broadcast = AddressText((const sockaddr *)&broadcast);
				}

				entry.addresses.push_back(item);
			}

			result.push_back(entry);
		}

		return result;
	}

#else

	typedef int (*GetAddressesFunction)(ifaddrs **);
	typedef void (*FreeAddressesFunction)(ifaddrs *);

	static bool Exists(const std::string &path)
	{
		return access(path.c_str(), F_OK) == 0;
	}

	static int InterfaceType(const std::string &name, unsigned int flags)
	{
#if defined(HX_MACOS) || defined(IPHONE)
		if (StartsWith(name, "pdp_ip"))
			return CONNECTION_CELLULAR;
		if (StartsWith(name, "utun") || StartsWith(name, "ipsec") || StartsWith(name, "ppp") || StartsWith(name, "tun") || StartsWith(name, "tap"))
			return CONNECTION_VPN;
#ifdef LIME_IF_MEDIA
		int handle = socket(AF_INET, SOCK_DGRAM, 0);

		if (handle >= 0)
		{
			ifmediareq request;
			memset(&request, 0, sizeof(request));
			strncpy(request.ifm_name, name.c_str(), sizeof(request.ifm_name) - 1);
			int answer = ioctl(handle, SIOCGIFMEDIA, &request);
			close(handle);

			if (answer == 0)
			{
				if (IFM_TYPE(request.ifm_current) == IFM_IEEE80211)
					return CONNECTION_WIFI;
				if (IFM_TYPE(request.ifm_current) == IFM_ETHER)
					return CONNECTION_ETHERNET;
			}
		}
#endif
#ifdef IPHONE
		if (name == "en0")
			return CONNECTION_WIFI;
#endif
		return StartsWith(name, "en") ? CONNECTION_ETHERNET : CONNECTION_OTHER;
#else
		const std::string folder = "/sys/class/net/" + name;

		if (Exists(folder + "/wireless") || Exists(folder + "/phy80211") || StartsWith(name, "wl"))
			return CONNECTION_WIFI;
		if (StartsWith(name, "rmnet") || StartsWith(name, "ccmni") || StartsWith(name, "wwan") || StartsWith(name, "ww"))
			return CONNECTION_CELLULAR;
		if (StartsWith(name, "bnep") || StartsWith(name, "bt-"))
			return CONNECTION_BLUETOOTH;
		if (StartsWith(name, "tun") || StartsWith(name, "tap") || StartsWith(name, "wg") || StartsWith(name, "ppp") || StartsWith(name, "tailscale") || (flags & IFF_POINTOPOINT))
			return CONNECTION_VPN;
		if (StartsWith(name, "et") || StartsWith(name, "en") || StartsWith(name, "usb"))
			return CONNECTION_ETHERNET;
		return CONNECTION_OTHER;
#endif
	}

	static int PrefixLength(const sockaddr *mask)
	{
		if (!mask)
			return 0;

		const uint8_t *bytes = mask->sa_family == AF_INET6 ? (const uint8_t *)&((const sockaddr_in6 *)mask)->sin6_addr : (const uint8_t *)&((const sockaddr_in *)mask)->sin_addr;
		const int count = mask->sa_family == AF_INET6 ? 16 : 4;
		int prefix = 0;

		for (int i = 0; i < count; ++i)
		{
			for (int bit = 7; bit >= 0; --bit)
			{
				if (!(bytes[i] & (1 << bit)))
					return prefix;
				++prefix;
			}
		}

		return prefix;
	}

#if defined(HX_LINUX)
	static void ReadRoutes(std::vector<Interface> &list)
	{
		char line[512];

		auto mark = [&list](const char *name, unsigned int metric)
		{
			for (Interface &entry : list)
			{
				if (entry.name != name || entry.loopback)
					continue;
				if (!entry.gateway || metric < entry.metric)
					entry.metric = metric;
				entry.gateway = true;
			}
		};

		if (FILE *file = fopen("/proc/net/route", "r"))
		{
			if (fgets(line, sizeof(line), file))
			{
				while (fgets(line, sizeof(line), file))
				{
					char name[64];
					unsigned long destination, gateway, mask;
					unsigned int flags, references, uses, metric;

					if (sscanf(line, "%63s %lx %lx %x %u %u %u %lx", name, &destination, &gateway, &flags, &references, &uses, &metric, &mask) == 8 && destination == 0 && mask == 0 && (flags & 1))
						mark(name, metric);
				}
			}

			fclose(file);
		}

		if (FILE *file = fopen("/proc/net/ipv6_route", "r"))
		{
			while (fgets(line, sizeof(line), file))
			{
				char destination[40], source[40], next[40], name[64];
				unsigned int length, sourceLength, metric, references, uses, flags;

				if (sscanf(line, "%39s %x %39s %x %39s %x %x %x %x %63s", destination, &length, source, &sourceLength, next, &metric, &references, &uses, &flags, name) == 10 && length == 0 && (flags & 2))
					mark(name, metric);
			}

			fclose(file);
		}
	}
#endif

	static std::vector<Interface> ReadInterfaces(bool everything)
	{
		std::vector<Interface> result;
		ifaddrs *list = nullptr;

#if defined(ANDROID)
		static GetAddressesFunction getAddresses = (GetAddressesFunction)dlsym(RTLD_DEFAULT, "getifaddrs");
		static FreeAddressesFunction freeAddresses = (FreeAddressesFunction)dlsym(RTLD_DEFAULT, "freeifaddrs");
#else
		static GetAddressesFunction getAddresses = getifaddrs;
		static FreeAddressesFunction freeAddresses = freeifaddrs;
#endif

		if (!getAddresses || !freeAddresses || getAddresses(&list) != 0)
			return result;

		for (ifaddrs *item = list; item; item = item->ifa_next)
		{
			if (!item->ifa_name)
				continue;

			Interface *entry = nullptr;

			for (Interface &other : result)
			{
				if (other.name == item->ifa_name)
					entry = &other;
			}

			if (!entry)
			{
				if (!everything && !(item->ifa_flags & IFF_UP))
					continue;

				result.push_back(Interface());
				entry = &result.back();
				entry->name = entry->label = item->ifa_name;
				entry->active = (item->ifa_flags & IFF_UP) && (item->ifa_flags & IFF_RUNNING);
				entry->loopback = (item->ifa_flags & IFF_LOOPBACK) != 0;
				entry->simulated = StartsWith(entry->name, "docker") || StartsWith(entry->name, "veth") || StartsWith(entry->name, "br-") || StartsWith(entry->name, "virbr") || StartsWith(entry->name, "vmnet") || StartsWith(entry->name, "vboxnet") || StartsWith(entry->name, "bridge") || StartsWith(entry->name, "awdl") || StartsWith(entry->name, "llw");
				entry->type = InterfaceType(entry->name, item->ifa_flags);
			}

			if (!item->ifa_addr || (item->ifa_addr->sa_family != AF_INET && item->ifa_addr->sa_family != AF_INET6))
				continue;

			InterfaceAddress address;
			address.version = item->ifa_addr->sa_family == AF_INET ? 4 : 6;
			address.address = AddressText(item->ifa_addr);
			address.prefix = PrefixLength(item->ifa_netmask);
			address.local = IsLinkLocal(item->ifa_addr);

			if (address.version == 4 && (item->ifa_flags & IFF_BROADCAST) && item->ifa_broadaddr)
				address.broadcast = AddressText(item->ifa_broadaddr);

			entry->addresses.push_back(address);
		}

		freeAddresses(list);

#if !defined(HX_MACOS) && !defined(IPHONE)
		if (everything)
		{
			for (Interface &entry : result)
			{
				if (FILE *file = fopen(("/sys/class/net/" + entry.name + "/mtu").c_str(), "r"))
				{
					if (fscanf(file, "%d", &entry.mtu) != 1)
						entry.mtu = 0;
					fclose(file);
				}
			}
		}
#endif

#if defined(HX_LINUX)
		ReadRoutes(result);
#endif
		return result;
	}

#endif

	static int FindType()
	{
		const std::vector<Interface> list = ReadInterfaces(false);

		if (list.empty())
			return CONNECTION_UNKNOWN;

		const Interface *best = nullptr;

		auto better = [](const Interface &a, const Interface &b)
		{
			if (a.gateway != b.gateway)
				return a.gateway;
			if (a.metric != b.metric)
				return a.metric < b.metric;
			return (a.type == CONNECTION_VPN) < (b.type == CONNECTION_VPN);
		};

		for (const Interface &entry : list)
		{
			if (!entry.Reachable() || (entry.simulated && !entry.gateway))
				continue;
			if (!best || better(entry, *best))
				best = &entry;
		}

		return best ? best->type : CONNECTION_NONE;
	}

#endif

	int Connectivity::GetType()
	{
#if !defined(LIME_CONNECTIVITY)
		return CONNECTION_UNKNOWN;
#elif defined(HX_WINDOWS)
		static std::atomic<int> current(CONNECTION_UNKNOWN);
		static std::atomic<bool> working(false);
		static std::atomic<ULONGLONG> checked(0);

		const ULONGLONG now = GetTickCount64();

		if (checked.load() == 0)
		{
			current = FindType();
			checked = now;
		}
		else if (now - checked.load() >= 1000 && !working.exchange(true))
		{
			std::thread([]()
			{
				current = FindType();
				checked = GetTickCount64();
				working = false;
			}).detach();
		}

		return current.load();
#else
		return FindType();
#endif
	}

	value Connectivity::GetInterfaces()
	{
#if !defined(LIME_CONNECTIVITY)
		return alloc_null();
#else
		const std::vector<Interface> list = ReadInterfaces(true);
		value result = alloc_array((int)list.size());

		for (size_t i = 0; i < list.size(); ++i)
		{
			const Interface &entry = list[i];
			value item = alloc_empty_object();
			alloc_field(item, val_id("name"), alloc_string(entry.name.c_str()));
			alloc_field(item, val_id("label"), alloc_string(entry.label.c_str()));
			alloc_field(item, val_id("type"), alloc_int(entry.type));
			alloc_field(item, val_id("mtu"), alloc_int(entry.mtu));
			alloc_field(item, val_id("active"), alloc_bool(entry.active));
			alloc_field(item, val_id("loopback"), alloc_bool(entry.loopback));
			alloc_field(item, val_id("gateway"), alloc_bool(entry.gateway));
			alloc_field(item, val_id("simulated"), alloc_bool(entry.simulated));

			value addresses = alloc_array((int)entry.addresses.size());

			for (size_t j = 0; j < entry.addresses.size(); ++j)
			{
				const InterfaceAddress &address = entry.addresses[j];
				value data = alloc_empty_object();
				alloc_field(data, val_id("address"), alloc_string(address.address.c_str()));
				alloc_field(data, val_id("broadcast"), alloc_string(address.broadcast.c_str()));
				alloc_field(data, val_id("prefix"), alloc_int(address.prefix));
				alloc_field(data, val_id("version"), alloc_int(address.version));
				alloc_field(data, val_id("local"), alloc_bool(address.local));
				val_array_set_i(addresses, (int)j, data);
			}

			alloc_field(item, val_id("addresses"), addresses);
			val_array_set_i(result, (int)i, item);
		}

		return result;
#endif
	}

} // namespace lime
