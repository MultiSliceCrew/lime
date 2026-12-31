#include <utils/Rust.h>

#include <algorithm>
#include <system_error>
#include <thread>
#include <vector>

typedef void (*ParallelJob)(void *context, int index);

static const size_t PARALLEL_BYTES = 1 << 19;
static const int PARALLEL_LIMIT = 4;

extern "C" int lime_parallel_jobs(size_t bytes)
{
	if (bytes < PARALLEL_BYTES)
		return 1;

	static const int processors = (int)std::thread::hardware_concurrency();
	return std::max(1, std::min(processors > 2 ? processors - 1 : processors, PARALLEL_LIMIT));
}

extern "C" void lime_parallel(int jobs, ParallelJob job, void *context)
{
	std::vector<std::thread> threads;
	int started = 1;

	try
	{
		threads.reserve(jobs);

		for (; started < jobs; started++)
			threads.emplace_back(job, context, started);
	}
	catch (const std::system_error &)
	{
	}

	for (int index = started; index < jobs; index++)
		job(context, index);

	job(context, 0);

	for (std::thread &thread : threads)
		thread.join();
}
