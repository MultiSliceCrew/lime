#include <SDL3/SDL.h>
#include <system/CFFIPointer.h>
#include <utils/Bytes.h>
#include <utils/File.h>
#include <utils/Rust.h>
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <mutex>
#include <vector>

// MiniAudio Implementation
#ifdef LIME_MINIAUDIO_WITH_SDL3
#define MA_ENABLE_ONLY_SPECIFIC_BACKENDS
#define MA_ENABLE_SDL3
#endif
#define MA_NO_ENCODING
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_GENERATION
#if defined(IPHONE) || defined(HX_MACOS)
#define MA_NO_RUNTIME_LINKING
#endif
#if defined(ANDROID) && !defined(MA_NO_AAUDIO)
#define MA_AAUDIO_MIN_ANDROID_SDK_VERSION 31
#endif
#define MA_IMPLEMENTATION
#include <miniaudio.h>

// Opus and Vorbis decoders
#include <extras/decoders/libopus/miniaudio_libopus.c>
#include <extras/decoders/libvorbis/miniaudio_libvorbis.c>

// Bridge and Reverb nodes
#include <extras/nodes/bridge/miniaudio_bridge_node.c>
#include <extras/nodes/reverb/miniaudio_reverb_node.c>

// Additional backends
#ifdef LIME_MINIAUDIO_WITH_SDL3
#include <extras/backends/sdl3/miniaudio_sdl3.c>
#endif

#ifdef ANDROID
#include <dlfcn.h>
#endif

namespace lime
{

	value alloc_ma_vec3f(ma_vec3f val)
	{
		value result = alloc_array(3);
		val_array_set_i(result, 0, alloc_float(val.x));
		val_array_set_i(result, 1, alloc_float(val.y));
		val_array_set_i(result, 2, alloc_float(val.z));
		return result;
	}

	struct ma_gc_root_state
	{
		AutoGCRoot *root;
		SDL_AtomicInt refCount;
	};

	static void ma_gc_root_state_release(ma_gc_root_state *state)
	{
		if (SDL_AddAtomicInt(&state->refCount, -1) == 1)
		{
			delete state;
		}
	}

	static void ma_gc_root_state_detach(ma_gc_root_state *state)
	{
		if (state)
		{
			delete state->root;

			state->root = nullptr;

			ma_gc_root_state_release(state);
		}
	}

	struct ma_log_job
	{
		ma_gc_root_state *state;
		int level;
		char *message;
	};

	static void ma_log_job_free(ma_log_job *job)
	{
		SDL_free(job->message);
		SDL_free(job);
	}

	static void ma_log_job_run(void *data)
	{
		ma_log_job *job = (ma_log_job *)data;

		if (job->state->root)
		{
			value callback = job->state->root->get();

			if (callback != NULL && !val_is_null(callback))
			{
				val_call2(callback, alloc_int(job->level), alloc_string(job->message));
			}
		}

		ma_gc_root_state_release(job->state);

		ma_log_job_free(job);
	}

	void lime_ma_log_callback_proc(void *pUserData, ma_uint32 level, const char *pMessage)
	{
		ma_gc_root_state *state = (ma_gc_root_state *)pUserData;

		value callback = (state && state->root) ? state->root->get() : NULL;

		if (!callback || val_is_null(callback))
		{
			return;
		}

		ma_log_job *job = (ma_log_job *)SDL_malloc(sizeof(ma_log_job));

		if (!job)
		{
			return;
		}

		SDL_AddAtomicInt(&state->refCount, 1);

		job->state = state;
		job->level = (int)level;
		job->message = SDL_strdup(pMessage ? pMessage : "");

		if (!SDL_RunOnMainThread(ma_log_job_run, job, false))
		{
			ma_gc_root_state_release(job->state);

			ma_log_job_free(job);
		}
	}

	static void ma_log_uninit_and_detach(ma_log *log)
	{
		ma_gc_root_state *states[MA_MAX_LOG_CALLBACKS];

		ma_uint32 count = 0;

#ifndef MA_NO_THREADING
		ma_mutex_lock(&log->lock);
#endif

		for (ma_uint32 i = 0; i < log->callbackCount; ++i)
		{
			if (log->callbacks[i].onLog == lime_ma_log_callback_proc)
			{
				states[count++] = (ma_gc_root_state *)log->callbacks[i].pUserData;
			}
		}

#ifndef MA_NO_THREADING
		ma_mutex_unlock(&log->lock);
#endif

		ma_log_uninit(log);

		for (ma_uint32 i = 0; i < count; ++i)
		{
			ma_gc_root_state_detach(states[i]);
		}
	}

	void gc_ma_log(value handle)
	{
		ma_log *log = (ma_log *)val_data(handle);

		if (log)
		{
			ma_log_uninit_and_detach(log);

			delete log;
		}
	}

	value lime_ma_log_init()
	{
		ma_log *log = new ma_log();

		if (ma_log_init(NULL, log) != MA_SUCCESS)
		{
			delete log;

			return alloc_null();
		}

		return CFFIPointer(log, gc_ma_log);
	}

	void lime_ma_log_uninit(value pLog)
	{
		ma_log *log = (ma_log *)val_data(pLog);

		if (log)
		{
			ma_log_uninit_and_detach(log);

			free_abstract(pLog);

			delete log;
		}
	}

	int lime_ma_log_register_callback(value pLog, value onLog)
	{
		ma_log *log = (ma_log *)val_data(pLog);

		if (!log)
		{
			return MA_INVALID_ARGS;
		}

		ma_gc_root_state *state = new ma_gc_root_state();

		SDL_SetAtomicInt(&state->refCount, 1);

		state->root = new AutoGCRoot(onLog);

		ma_result result = ma_log_register_callback(log, ma_log_callback_init(lime_ma_log_callback_proc, state));

		if (result != MA_SUCCESS)
		{
			ma_gc_root_state_detach(state);
		}

		return result;
	}

	int lime_ma_log_unregister_callback(value pLog, value onLog)
	{
		ma_log *log = (ma_log *)val_data(pLog);

		if (!log)
		{
			return MA_INVALID_ARGS;
		}

		ma_log_callback callback = {lime_ma_log_callback_proc, nullptr};

#ifndef MA_NO_THREADING
		ma_mutex_lock(&log->lock);
#endif

		for (ma_uint32 i = 0; i < log->callbackCount; ++i)
		{
			ma_gc_root_state *state = (ma_gc_root_state *)log->callbacks[i].pUserData;

			if (state && state->root && state->root->get() == onLog)
			{
				callback = log->callbacks[i];
				break;
			}
		}

#ifndef MA_NO_THREADING
		ma_mutex_unlock(&log->lock);
#endif

		ma_result result = ma_log_unregister_callback(log, callback);

		if (result == MA_SUCCESS)
		{
			ma_gc_root_state_detach((ma_gc_root_state *)callback.pUserData);
		}

		return result;
	}

	int lime_ma_log_post(value pLog, int level, value pMessage)
	{
		return ma_log_post((ma_log *)val_data(pLog), level, val_string(pMessage));
	}

	ma_result ma_decoder_read_callback(ma_decoder *pDecoder, void *pBufferOut, size_t bytesToRead, size_t *pBytesRead)
	{
		if (pDecoder)
		{
			size_t bytesRead = ((File *)pDecoder->pUserData)->Read(pBufferOut, bytesToRead);

			if (pBytesRead != NULL)
			{
				(*pBytesRead) = bytesRead;
			}

			return (bytesRead == 0 && bytesToRead > 0) ? MA_AT_END : MA_SUCCESS;
		}

		return MA_ERROR;
	}

	ma_result ma_decoder_seek_callback(ma_decoder *pDecoder, ma_int64 byteOffset, ma_seek_origin origin)
	{
		if (pDecoder)
		{
			switch (origin)
			{
				case MA_SEEK_SET:
					return ((File *)pDecoder->pUserData)->Seek(byteOffset, SEEK_SET) < 0 ? MA_ERROR : MA_SUCCESS;

				case MA_SEEK_CUR:
					return ((File *)pDecoder->pUserData)->Seek(byteOffset, SEEK_CUR) < 0 ? MA_ERROR : MA_SUCCESS;

				case MA_SEEK_END:
					return ((File *)pDecoder->pUserData)->Seek(byteOffset, SEEK_END) < 0 ? MA_ERROR : MA_SUCCESS;

				default:
					return MA_INVALID_ARGS;
			}
		}

		return MA_ERROR;
	}

	ma_result ma_decoder_tell_callback(ma_decoder *pDecoder, ma_int64 *pCursor)
	{
		if (pDecoder)
		{
			ma_int64 position = ((File *)pDecoder->pUserData)->Tell();

			if (position >= 0)
			{
				if (pCursor != NULL)
				{
					(*pCursor) = position;
				}

				return MA_SUCCESS;
			}
		}

		return MA_ERROR;
	}

	void gc_ma_decoder(value handle)
	{
		ma_decoder *decoder = (ma_decoder *)val_data(handle);

		if (decoder)
		{
			if (decoder->onRead == ma_decoder_read_callback)
			{
				File *file = (File *)decoder->pUserData;

				file->Close();

				delete file;
			}

			ma_decoder_uninit(decoder);

			delete decoder;
		}
	}

	value lime_ma_decoder_init_file(value pFilePath, value pConfig)
	{
		File *file = new File(val_string(pFilePath), "rb");

		if (!file->handle)
		{
			delete file;

			return alloc_null();
		}

		ma_decoder_config decoderConfig = ma_decoder_config_init_default();

		if (!val_is_null(pConfig))
		{
			decoderConfig.format = (ma_format)val_int(val_field(pConfig, val_id("format")));
			decoderConfig.channels = val_int(val_field(pConfig, val_id("channels")));
			decoderConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		}

		ma_decoding_backend_vtable *pBackendVTables[] = {ma_decoding_backend_libvorbis, ma_decoding_backend_libopus, ma_decoding_backend_wav, ma_decoding_backend_flac, ma_decoding_backend_mp3};

		decoderConfig.ppBackendVTables = pBackendVTables;

		decoderConfig.backendCount = sizeof(pBackendVTables) / sizeof(pBackendVTables[0]);

		ma_decoder *decoder = new ma_decoder();

		ma_result result = ma_decoder_init(ma_decoder_read_callback, ma_decoder_seek_callback, ma_decoder_tell_callback, file, &decoderConfig, decoder);

		if (result != MA_SUCCESS)
		{
			file->Close();

			delete file;

			delete decoder;

			return alloc_null();
		}

		return CFFIPointer(decoder, gc_ma_decoder);
	}

	value lime_ma_decoder_init_memory(value pData, value pConfig)
	{
		Bytes bytes(pData);

		File *file = new File(&bytes, true);

		if (!file->handle)
		{
			delete file;

			return alloc_null();
		}

		ma_decoder_config decoderConfig = ma_decoder_config_init_default();

		if (!val_is_null(pConfig))
		{
			decoderConfig.format = (ma_format)val_int(val_field(pConfig, val_id("format")));
			decoderConfig.channels = val_int(val_field(pConfig, val_id("channels")));
			decoderConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		}

		ma_decoding_backend_vtable *pBackendVTables[] = {ma_decoding_backend_libvorbis, ma_decoding_backend_libopus, ma_decoding_backend_wav, ma_decoding_backend_flac, ma_decoding_backend_mp3};

		decoderConfig.ppBackendVTables = pBackendVTables;

		decoderConfig.backendCount = sizeof(pBackendVTables) / sizeof(pBackendVTables[0]);

		ma_decoder *decoder = new ma_decoder();

		ma_result result = ma_decoder_init(ma_decoder_read_callback, ma_decoder_seek_callback, ma_decoder_tell_callback, file, &decoderConfig, decoder);

		if (result != MA_SUCCESS)
		{
			file->Close();

			delete file;

			delete decoder;

			return alloc_null();
		}

		return CFFIPointer(decoder, gc_ma_decoder);
	}

	void lime_ma_decoder_uninit(value pDecoder)
	{
		ma_decoder *decoder = (ma_decoder *)val_data(pDecoder);

		if (decoder)
		{
			if (decoder->onRead == ma_decoder_read_callback)
			{
				File *file = (File *)decoder->pUserData;

				file->Close();

				delete file;
			}

			ma_decoder_uninit(decoder);

			free_abstract(pDecoder);

			delete decoder;
		}
	}

	value lime_ma_decoder_read_pcm_frames(value pDecoder, value pFrames, value frameCount)
	{
		ma_uint64 framesRead = 0;

		ma_decoder_read_pcm_frames((ma_decoder *)val_data(pDecoder), (void *)val_data(pFrames), (ma_uint64)val_int64(frameCount), &framesRead);

		return alloc_int64(framesRead);
	}

	int lime_ma_decoder_seek_to_pcm_frame(value pDecoder, value frameIndex)
	{
		return ma_decoder_seek_to_pcm_frame((ma_decoder *)val_data(pDecoder), (ma_uint64)val_int64(frameIndex));
	}

	value lime_ma_decoder_get_data_format(value pDecoder)
	{
		ma_format format;
		ma_uint32 channels;
		ma_uint32 sampleRate;
		ma_channel channelMap[MA_MAX_CHANNELS];

		if (ma_decoder_get_data_format((ma_decoder *)val_data(pDecoder), &format, &channels, &sampleRate, channelMap, MA_MAX_CHANNELS) != MA_SUCCESS)
		{
			return alloc_null();
		}

		value data_format = alloc_empty_object();

		alloc_field(data_format, val_id("format"), alloc_int(format));
		alloc_field(data_format, val_id("channels"), alloc_int(channels));
		alloc_field(data_format, val_id("sampleRate"), alloc_int(sampleRate));

		value jChannelMap = alloc_array(channels);

		for (ma_uint32 i = 0; i < channels; i++)
		{
			val_array_set_i(jChannelMap, i, alloc_int(channelMap[i]));
		}

		alloc_field(data_format, val_id("channelMap"), jChannelMap);

		return data_format;
	}

	value lime_ma_decoder_get_cursor_in_pcm_frames(value pDecoder)
	{
		ma_uint64 cursor = 0;

		ma_decoder_get_cursor_in_pcm_frames((ma_decoder *)val_data(pDecoder), &cursor);

		return alloc_int64(cursor);
	}

	value lime_ma_decoder_get_length_in_pcm_frames(value pDecoder)
	{
		ma_uint64 length = 0;

		ma_decoder_get_length_in_pcm_frames((ma_decoder *)val_data(pDecoder), &length);

		return alloc_int64(length);
	}

	value lime_ma_decoder_get_available_frames(value pDecoder)
	{
		ma_uint64 availableFrames = 0;

		ma_decoder_get_available_frames((ma_decoder *)val_data(pDecoder), &availableFrames);

		return alloc_int64(availableFrames);
	}

	void gc_ma_audio_buffer(value handle)
	{
		ma_audio_buffer *buffer = (ma_audio_buffer *)val_data(handle);

		if (buffer)
		{
			ma_audio_buffer_uninit(buffer);

			delete buffer;
		}
	}

	value lime_ma_audio_buffer_init(value pConfig)
	{
		ma_audio_buffer_config bufferConfig;

		MA_ZERO_OBJECT(&bufferConfig);

		bufferConfig.format = (ma_format)val_int(val_field(pConfig, val_id("format")));
		bufferConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		bufferConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		bufferConfig.sizeInFrames = (ma_uint64)val_int64(val_field(pConfig, val_id("sizeInFrames")));
		bufferConfig.pData = (void *)val_data(val_field(pConfig, val_id("pData")));

		ma_audio_buffer *buffer = new ma_audio_buffer();

		if (ma_audio_buffer_init(&bufferConfig, buffer) != MA_SUCCESS)
		{
			delete buffer;

			return alloc_null();
		}

		return CFFIPointer(buffer, gc_ma_audio_buffer);
	}

	value lime_ma_audio_buffer_init_and_copy_data(value pConfig)
	{
		ma_audio_buffer_config bufferConfig;

		MA_ZERO_OBJECT(&bufferConfig);

		bufferConfig.format = (ma_format)val_int(val_field(pConfig, val_id("format")));
		bufferConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		bufferConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		bufferConfig.sizeInFrames = (ma_uint64)val_int64(val_field(pConfig, val_id("sizeInFrames")));
		bufferConfig.pData = (void *)val_data(val_field(pConfig, val_id("pData")));

		ma_audio_buffer *buffer = new ma_audio_buffer();

		if (ma_audio_buffer_init_and_copy_data(&bufferConfig, buffer) != MA_SUCCESS)
		{
			delete buffer;

			return alloc_null();
		}

		return CFFIPointer(buffer, gc_ma_audio_buffer);
	}

	void lime_ma_audio_buffer_uninit(value pAudioBuffer)
	{
		ma_audio_buffer *buffer = (ma_audio_buffer *)val_data(pAudioBuffer);

		if (buffer)
		{
			ma_audio_buffer_uninit(buffer);

			free_abstract(pAudioBuffer);

			delete buffer;
		}
	}

	value lime_ma_audio_buffer_read_pcm_frames(value pAudioBuffer, value pFrames, value frameCount)
	{
		ma_uint64 framesRead = 0;

		ma_audio_buffer_read_pcm_frames((ma_audio_buffer *)val_data(pAudioBuffer), (void *)val_data(pFrames), (ma_uint64)val_int64(frameCount), &framesRead);

		return alloc_int64(framesRead);
	}

	int lime_ma_audio_buffer_seek_to_pcm_frame(value pAudioBuffer, value frameIndex)
	{
		return ma_audio_buffer_seek_to_pcm_frame((ma_audio_buffer *)val_data(pAudioBuffer), (ma_uint64)val_int64(frameIndex));
	}

	value lime_ma_audio_buffer_map(value pAudioBuffer, value ppFramesOut, value frameCount)
	{
		ma_uint64 pFrameCount = (ma_uint64)val_int64(frameCount);

		ma_audio_buffer_map((ma_audio_buffer *)val_data(pAudioBuffer), (void **)val_data(ppFramesOut), &pFrameCount);

		return alloc_int64(pFrameCount);
	}

	int lime_ma_audio_buffer_unmap(value pAudioBuffer, value frameCount)
	{
		return ma_audio_buffer_unmap((ma_audio_buffer *)val_data(pAudioBuffer), (ma_uint64)val_int64(frameCount));
	}

	bool lime_ma_audio_buffer_at_end(value pAudioBuffer)
	{
		return ma_audio_buffer_at_end((ma_audio_buffer *)val_data(pAudioBuffer));
	}

	value lime_ma_audio_buffer_get_cursor_in_pcm_frames(value pAudioBuffer)
	{
		ma_uint64 cursor = 0;

		ma_audio_buffer_get_cursor_in_pcm_frames((ma_audio_buffer *)val_data(pAudioBuffer), &cursor);

		return alloc_int64(cursor);
	}

	value lime_ma_audio_buffer_get_length_in_pcm_frames(value pAudioBuffer)
	{
		ma_uint64 length = 0;

		ma_audio_buffer_get_length_in_pcm_frames((ma_audio_buffer *)val_data(pAudioBuffer), &length);

		return alloc_int64(length);
	}

	value lime_ma_audio_buffer_get_available_frames(value pAudioBuffer)
	{
		ma_uint64 availableFrames = 0;

		ma_audio_buffer_get_available_frames((ma_audio_buffer *)val_data(pAudioBuffer), &availableFrames);

		return alloc_int64(availableFrames);
	}

	void gc_ma_audio_ring_buffer(value handle)
	{
		ma_audio_ring_buffer *ringBuffer = (ma_audio_ring_buffer *)val_data(handle);

		if (ringBuffer)
		{
			ma_audio_ring_buffer_uninit(ringBuffer);

			delete ringBuffer;
		}
	}

	value lime_ma_audio_ring_buffer_init(value pConfig)
	{
		ma_audio_ring_buffer_config ringBufferConfig;

		MA_ZERO_OBJECT(&ringBufferConfig);

		ringBufferConfig.format = (ma_format)val_int(val_field(pConfig, val_id("format")));
		ringBufferConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		ringBufferConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		ringBufferConfig.sizeInFrames = val_int(val_field(pConfig, val_id("sizeInFrames")));

		ma_audio_ring_buffer *ringBuffer = new ma_audio_ring_buffer();

		if (ma_audio_ring_buffer_init(&ringBufferConfig, ringBuffer) != MA_SUCCESS)
		{
			delete ringBuffer;

			return alloc_null();
		}

		return CFFIPointer(ringBuffer, gc_ma_audio_ring_buffer);
	}

	void lime_ma_audio_ring_buffer_uninit(value pRingBuffer)
	{
		ma_audio_ring_buffer *ringBuffer = (ma_audio_ring_buffer *)val_data(pRingBuffer);

		if (ringBuffer)
		{
			ma_audio_ring_buffer_uninit(ringBuffer);

			free_abstract(pRingBuffer);

			delete ringBuffer;
		}
	}

	int lime_ma_audio_ring_buffer_map_produce(value pRingBuffer, int frameCount, value ppMappedBuffer)
	{
		return ma_audio_ring_buffer_map_produce((ma_audio_ring_buffer *)val_data(pRingBuffer), frameCount, (void **)val_data(ppMappedBuffer));
	}

	void lime_ma_audio_ring_buffer_unmap_produce(value pRingBuffer, int frameCount)
	{
		ma_audio_ring_buffer_unmap_produce((ma_audio_ring_buffer *)val_data(pRingBuffer), frameCount);
	}

	int lime_ma_audio_ring_buffer_map_consume(value pRingBuffer, int frameCount, value ppMappedBuffer)
	{
		return ma_audio_ring_buffer_map_consume((ma_audio_ring_buffer *)val_data(pRingBuffer), frameCount, (void **)val_data(ppMappedBuffer));
	}

	void lime_ma_audio_ring_buffer_unmap_consume(value pRingBuffer, int frameCount)
	{
		ma_audio_ring_buffer_unmap_consume((ma_audio_ring_buffer *)val_data(pRingBuffer), frameCount);
	}

	int lime_ma_audio_ring_buffer_write_pcm_frames(value pRingBuffer, value pFrames, int frameCount)
	{
		ma_uint32 framesWritten = 0;

		ma_audio_ring_buffer_write_pcm_frames((ma_audio_ring_buffer *)val_data(pRingBuffer), (void *)val_data(pFrames), frameCount, &framesWritten);

		return framesWritten;
	}

	int lime_ma_audio_ring_buffer_read_pcm_frames(value pRingBuffer, value pFrames, int frameCount)
	{
		ma_uint32 framesRead = 0;

		ma_audio_ring_buffer_read_pcm_frames((ma_audio_ring_buffer *)val_data(pRingBuffer), (void *)val_data(pFrames), frameCount, &framesRead);

		return framesRead;
	}

	int lime_ma_audio_ring_buffer_get_length_in_pcm_frames(value pRingBuffer)
	{
		ma_uint32 length = 0;

		ma_audio_ring_buffer_get_length_in_pcm_frames((ma_audio_ring_buffer *)val_data(pRingBuffer), &length);

		return length;
	}

	int lime_ma_node_attach_output_bus(value pNode, int outputBusIndex, value pOtherNode, int otherNodeInputBusIndex)
	{
		return ma_node_attach_output_bus((ma_node *)val_data(pNode), outputBusIndex, (ma_node *)val_data(pOtherNode), otherNodeInputBusIndex);
	}

	int lime_ma_node_detach_output_bus(value pNode, int outputBusIndex)
	{
		return ma_node_detach_output_bus((ma_node *)val_data(pNode), outputBusIndex);
	}

	int lime_ma_node_detach_all_output_buses(value pNode)
	{
		return ma_node_detach_all_output_buses((ma_node *)val_data(pNode));
	}

	void gc_ma_biquad_node(value handle)
	{
		ma_biquad_node *biquadNode = (ma_biquad_node *)val_data(handle);

		if (biquadNode)
		{
			ma_biquad_node_uninit(biquadNode, NULL);

			delete biquadNode;
		}
	}

	value lime_ma_biquad_node_init(value pNodeGraph, value pConfig)
	{
		ma_biquad_config biquadConfig;

		biquadConfig.format = ma_format_f32;
		biquadConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		biquadConfig.b0 = val_number(val_field(pConfig, val_id("b0")));
		biquadConfig.b1 = val_number(val_field(pConfig, val_id("b1")));
		biquadConfig.b2 = val_number(val_field(pConfig, val_id("b2")));
		biquadConfig.a0 = val_number(val_field(pConfig, val_id("a0")));
		biquadConfig.a1 = val_number(val_field(pConfig, val_id("a1")));
		biquadConfig.a2 = val_number(val_field(pConfig, val_id("a2")));

		ma_biquad_node_config biquadNodeConfig;

		biquadNodeConfig.nodeConfig = ma_node_config_init();
		biquadNodeConfig.biquad = biquadConfig;

		ma_biquad_node *biquadNode = new ma_biquad_node();

		if (ma_biquad_node_init((ma_node_graph *)val_data(pNodeGraph), &biquadNodeConfig, NULL, biquadNode) != MA_SUCCESS)
		{
			delete biquadNode;

			return alloc_null();
		}

		return CFFIPointer(biquadNode, gc_ma_biquad_node);
	}

	int lime_ma_biquad_node_reinit(value pConfig, value pNode)
	{
		ma_biquad_config biquadConfig;

		biquadConfig.format = ma_format_f32;
		biquadConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		biquadConfig.b0 = val_number(val_field(pConfig, val_id("b0")));
		biquadConfig.b1 = val_number(val_field(pConfig, val_id("b1")));
		biquadConfig.b2 = val_number(val_field(pConfig, val_id("b2")));
		biquadConfig.a0 = val_number(val_field(pConfig, val_id("a0")));
		biquadConfig.a1 = val_number(val_field(pConfig, val_id("a1")));
		biquadConfig.a2 = val_number(val_field(pConfig, val_id("a2")));

		return ma_biquad_node_reinit(&biquadConfig, (ma_biquad_node *)val_data(pNode));
	}

	void lime_ma_biquad_node_uninit(value pNode)
	{
		ma_biquad_node *biquadNode = (ma_biquad_node *)val_data(pNode);

		if (biquadNode)
		{
			ma_biquad_node_uninit(biquadNode, NULL);

			free_abstract(pNode);

			delete biquadNode;
		}
	}

	void gc_ma_lpf_node(value handle)
	{
		ma_lpf_node *lpfNode = (ma_lpf_node *)val_data(handle);

		if (lpfNode)
		{
			ma_lpf_node_uninit(lpfNode, NULL);

			delete lpfNode;
		}
	}

	value lime_ma_lpf_node_init(value pNodeGraph, value pConfig)
	{
		ma_lpf_config lpfConfig;

		lpfConfig.format = ma_format_f32;
		lpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		lpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		lpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		lpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		ma_lpf_node_config lpfNodeConfig;

		lpfNodeConfig.nodeConfig = ma_node_config_init();
		lpfNodeConfig.lpf = lpfConfig;

		ma_lpf_node *lpfNode = new ma_lpf_node();

		if (ma_lpf_node_init((ma_node_graph *)val_data(pNodeGraph), &lpfNodeConfig, NULL, lpfNode) != MA_SUCCESS)
		{
			delete lpfNode;

			return alloc_null();
		}

		return CFFIPointer(lpfNode, gc_ma_lpf_node);
	}

	int lime_ma_lpf_node_reinit(value pConfig, value pNode)
	{
		ma_lpf_config lpfConfig;

		lpfConfig.format = ma_format_f32;
		lpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		lpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		lpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		lpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		return ma_lpf_node_reinit(&lpfConfig, (ma_lpf_node *)val_data(pNode));
	}

	void lime_ma_lpf_node_uninit(value pNode)
	{
		ma_lpf_node *lpfNode = (ma_lpf_node *)val_data(pNode);

		if (lpfNode)
		{
			ma_lpf_node_uninit(lpfNode, NULL);

			free_abstract(pNode);

			delete lpfNode;
		}
	}

	void gc_ma_hpf_node(value handle)
	{
		ma_hpf_node *hpfNode = (ma_hpf_node *)val_data(handle);

		if (hpfNode)
		{
			ma_hpf_node_uninit(hpfNode, NULL);

			delete hpfNode;
		}
	}

	value lime_ma_hpf_node_init(value pNodeGraph, value pConfig)
	{
		ma_hpf_config hpfConfig;

		hpfConfig.format = ma_format_f32;
		hpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		hpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		hpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		hpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		ma_hpf_node_config hpfNodeConfig;

		hpfNodeConfig.nodeConfig = ma_node_config_init();
		hpfNodeConfig.hpf = hpfConfig;

		ma_hpf_node *hpfNode = new ma_hpf_node();

		if (ma_hpf_node_init((ma_node_graph *)val_data(pNodeGraph), &hpfNodeConfig, NULL, hpfNode) != MA_SUCCESS)
		{
			delete hpfNode;

			return alloc_null();
		}

		return CFFIPointer(hpfNode, gc_ma_hpf_node);
	}

	int lime_ma_hpf_node_reinit(value pConfig, value pNode)
	{
		ma_hpf_config hpfConfig;

		hpfConfig.format = ma_format_f32;
		hpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		hpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		hpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		hpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		return ma_hpf_node_reinit(&hpfConfig, (ma_hpf_node *)val_data(pNode));
	}

	void lime_ma_hpf_node_uninit(value pNode)
	{
		ma_hpf_node *hpfNode = (ma_hpf_node *)val_data(pNode);

		if (hpfNode)
		{
			ma_hpf_node_uninit(hpfNode, NULL);

			free_abstract(pNode);

			delete hpfNode;
		}
	}

	void gc_ma_bpf_node(value handle)
	{
		ma_bpf_node *bpfNode = (ma_bpf_node *)val_data(handle);

		if (bpfNode)
		{
			ma_bpf_node_uninit(bpfNode, NULL);

			delete bpfNode;
		}
	}

	value lime_ma_bpf_node_init(value pNodeGraph, value pConfig)
	{
		ma_bpf_config bpfConfig;

		bpfConfig.format = ma_format_f32;
		bpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		bpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		bpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		bpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		ma_bpf_node_config bpfNodeConfig;

		bpfNodeConfig.nodeConfig = ma_node_config_init();
		bpfNodeConfig.bpf = bpfConfig;

		ma_bpf_node *bpfNode = new ma_bpf_node();

		if (ma_bpf_node_init((ma_node_graph *)val_data(pNodeGraph), &bpfNodeConfig, NULL, bpfNode) != MA_SUCCESS)
		{
			delete bpfNode;

			return alloc_null();
		}

		return CFFIPointer(bpfNode, gc_ma_bpf_node);
	}

	int lime_ma_bpf_node_reinit(value pConfig, value pNode)
	{
		ma_bpf_config bpfConfig;

		bpfConfig.format = ma_format_f32;
		bpfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		bpfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		bpfConfig.cutoffFrequency = val_number(val_field(pConfig, val_id("cutoffFrequency")));
		bpfConfig.order = val_int(val_field(pConfig, val_id("order")));

		return ma_bpf_node_reinit(&bpfConfig, (ma_bpf_node *)val_data(pNode));
	}

	void lime_ma_bpf_node_uninit(value pNode)
	{
		ma_bpf_node *bpfNode = (ma_bpf_node *)val_data(pNode);

		if (bpfNode)
		{
			ma_bpf_node_uninit(bpfNode, NULL);

			free_abstract(pNode);

			delete bpfNode;
		}
	}

	void gc_ma_notch_node(value handle)
	{
		ma_notch_node *notchNode = (ma_notch_node *)val_data(handle);

		if (notchNode)
		{
			ma_notch_node_uninit(notchNode, NULL);

			delete notchNode;
		}
	}

	value lime_ma_notch_node_init(value pNodeGraph, value pConfig)
	{
		ma_notch_config notchConfig;

		notchConfig.format = ma_format_f32;
		notchConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		notchConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		notchConfig.q = val_number(val_field(pConfig, val_id("q")));
		notchConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		ma_notch_node_config notchNodeConfig;

		notchNodeConfig.nodeConfig = ma_node_config_init();
		notchNodeConfig.notch = notchConfig;

		ma_notch_node *notchNode = new ma_notch_node();

		if (ma_notch_node_init((ma_node_graph *)val_data(pNodeGraph), &notchNodeConfig, NULL, notchNode) != MA_SUCCESS)
		{
			delete notchNode;

			return alloc_null();
		}

		return CFFIPointer(notchNode, gc_ma_notch_node);
	}

	int lime_ma_notch_node_reinit(value pConfig, value pNode)
	{
		ma_notch_config notchConfig;

		notchConfig.format = ma_format_f32;
		notchConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		notchConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		notchConfig.q = val_number(val_field(pConfig, val_id("q")));
		notchConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		return ma_notch_node_reinit(&notchConfig, (ma_notch_node *)val_data(pNode));
	}

	void lime_ma_notch_node_uninit(value pNode)
	{
		ma_notch_node *notchNode = (ma_notch_node *)val_data(pNode);

		if (notchNode)
		{
			ma_notch_node_uninit(notchNode, NULL);

			free_abstract(pNode);

			delete notchNode;
		}
	}

	void gc_ma_peak_node(value handle)
	{
		ma_peak_node *peakNode = (ma_peak_node *)val_data(handle);

		if (peakNode)
		{
			ma_peak_node_uninit(peakNode, NULL);

			delete peakNode;
		}
	}

	value lime_ma_peak_node_init(value pNodeGraph, value pConfig)
	{
		ma_peak_config peakConfig;

		peakConfig.format = ma_format_f32;
		peakConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		peakConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		peakConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		peakConfig.q = val_number(val_field(pConfig, val_id("q")));
		peakConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		ma_peak_node_config peakNodeConfig;

		peakNodeConfig.nodeConfig = ma_node_config_init();
		peakNodeConfig.peak = peakConfig;

		ma_peak_node *peakNode = new ma_peak_node();

		if (ma_peak_node_init((ma_node_graph *)val_data(pNodeGraph), &peakNodeConfig, NULL, peakNode) != MA_SUCCESS)
		{
			delete peakNode;

			return alloc_null();
		}

		return CFFIPointer(peakNode, gc_ma_peak_node);
	}

	int lime_ma_peak_node_reinit(value pConfig, value pNode)
	{
		ma_peak_config peakConfig;

		peakConfig.format = ma_format_f32;
		peakConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		peakConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		peakConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		peakConfig.q = val_number(val_field(pConfig, val_id("q")));
		peakConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		return ma_peak_node_reinit(&peakConfig, (ma_peak_node *)val_data(pNode));
	}

	void lime_ma_peak_node_uninit(value pNode)
	{
		ma_peak_node *peakNode = (ma_peak_node *)val_data(pNode);

		if (peakNode)
		{
			ma_peak_node_uninit(peakNode, NULL);

			free_abstract(pNode);

			delete peakNode;
		}
	}

	void gc_ma_loshelf_node(value handle)
	{
		ma_loshelf_node *loshelfNode = (ma_loshelf_node *)val_data(handle);

		if (loshelfNode)
		{
			ma_loshelf_node_uninit(loshelfNode, NULL);

			delete loshelfNode;
		}
	}

	value lime_ma_loshelf_node_init(value pNodeGraph, value pConfig)
	{
		ma_loshelf_config loshelfConfig;

		loshelfConfig.format = ma_format_f32;
		loshelfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		loshelfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		loshelfConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		loshelfConfig.shelfSlope = val_number(val_field(pConfig, val_id("shelfSlope")));
		loshelfConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		ma_loshelf_node_config loshelfNodeConfig;

		loshelfNodeConfig.nodeConfig = ma_node_config_init();
		loshelfNodeConfig.loshelf = loshelfConfig;

		ma_loshelf_node *loshelfNode = new ma_loshelf_node();

		if (ma_loshelf_node_init((ma_node_graph *)val_data(pNodeGraph), &loshelfNodeConfig, NULL, loshelfNode) != MA_SUCCESS)
		{
			delete loshelfNode;

			return alloc_null();
		}

		return CFFIPointer(loshelfNode, gc_ma_loshelf_node);
	}

	int lime_ma_loshelf_node_reinit(value pConfig, value pNode)
	{
		ma_loshelf_config loshelfConfig;

		loshelfConfig.format = ma_format_f32;
		loshelfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		loshelfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		loshelfConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		loshelfConfig.shelfSlope = val_number(val_field(pConfig, val_id("shelfSlope")));
		loshelfConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		return ma_loshelf_node_reinit(&loshelfConfig, (ma_loshelf_node *)val_data(pNode));
	}

	void lime_ma_loshelf_node_uninit(value pNode)
	{
		ma_loshelf_node *loshelfNode = (ma_loshelf_node *)val_data(pNode);

		if (loshelfNode)
		{
			ma_loshelf_node_uninit(loshelfNode, NULL);

			free_abstract(pNode);

			delete loshelfNode;
		}
	}

	void gc_ma_hishelf_node(value handle)
	{
		ma_hishelf_node *hishelfNode = (ma_hishelf_node *)val_data(handle);

		if (hishelfNode)
		{
			ma_hishelf_node_uninit(hishelfNode, NULL);

			delete hishelfNode;
		}
	}

	value lime_ma_hishelf_node_init(value pNodeGraph, value pConfig)
	{
		ma_hishelf_config hishelfConfig;

		hishelfConfig.format = ma_format_f32;
		hishelfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		hishelfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		hishelfConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		hishelfConfig.shelfSlope = val_number(val_field(pConfig, val_id("shelfSlope")));
		hishelfConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		ma_hishelf_node_config hishelfNodeConfig;

		hishelfNodeConfig.nodeConfig = ma_node_config_init();
		hishelfNodeConfig.hishelf = hishelfConfig;

		ma_hishelf_node *hishelfNode = new ma_hishelf_node();

		if (ma_hishelf_node_init((ma_node_graph *)val_data(pNodeGraph), &hishelfNodeConfig, NULL, hishelfNode) != MA_SUCCESS)
		{
			delete hishelfNode;

			return alloc_null();
		}

		return CFFIPointer(hishelfNode, gc_ma_hishelf_node);
	}

	int lime_ma_hishelf_node_reinit(value pConfig, value pNode)
	{
		ma_hishelf_config hishelfConfig;

		hishelfConfig.format = ma_format_f32;
		hishelfConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		hishelfConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		hishelfConfig.gainDB = val_number(val_field(pConfig, val_id("gainDB")));
		hishelfConfig.shelfSlope = val_number(val_field(pConfig, val_id("shelfSlope")));
		hishelfConfig.frequency = val_number(val_field(pConfig, val_id("frequency")));

		return ma_hishelf_node_reinit(&hishelfConfig, (ma_hishelf_node *)val_data(pNode));
	}

	void lime_ma_hishelf_node_uninit(value pNode)
	{
		ma_hishelf_node *hishelfNode = (ma_hishelf_node *)val_data(pNode);

		if (hishelfNode)
		{
			ma_hishelf_node_uninit(hishelfNode, NULL);

			free_abstract(pNode);

			delete hishelfNode;
		}
	}

	void gc_ma_delay_node(value handle)
	{
		ma_delay_node *delayNode = (ma_delay_node *)val_data(handle);

		if (delayNode)
		{
			ma_delay_node_uninit(delayNode, NULL);

			delete delayNode;
		}
	}

	value lime_ma_delay_node_init(value pNodeGraph, value pConfig)
	{
		ma_delay_config delayConfig;

		delayConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		delayConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		delayConfig.delayInFrames = val_int(val_field(pConfig, val_id("delayInFrames")));
		delayConfig.decay = val_number(val_field(pConfig, val_id("decay")));

		ma_delay_node_config delayNodeConfig;

		delayNodeConfig.nodeConfig = ma_node_config_init();
		delayNodeConfig.delay = delayConfig;

		ma_delay_node *delayNode = new ma_delay_node();

		if (ma_delay_node_init((ma_node_graph *)val_data(pNodeGraph), &delayNodeConfig, NULL, delayNode) != MA_SUCCESS)
		{
			delete delayNode;

			return alloc_null();
		}

		return CFFIPointer(delayNode, gc_ma_delay_node);
	}

	void lime_ma_delay_node_uninit(value pDelayNode)
	{
		ma_delay_node *delayNode = (ma_delay_node *)val_data(pDelayNode);

		if (delayNode)
		{
			ma_delay_node_uninit(delayNode, NULL);

			free_abstract(pDelayNode);

			delete delayNode;
		}
	}

	void lime_ma_delay_node_set_decay(value pDelayNode, double value)
	{
		ma_delay_node_set_decay((ma_delay_node *)val_data(pDelayNode), value);
	}

	double lime_ma_delay_node_get_decay(value pDelayNode)
	{
		return ma_delay_node_get_decay((ma_delay_node *)val_data(pDelayNode));
	}

	void gc_ma_bridge_node(value handle)
	{
		ma_bridge_node *bridgeNode = (ma_bridge_node *)val_data(handle);

		if (bridgeNode)
		{
			ma_bridge_node_uninit(bridgeNode, NULL);

			delete bridgeNode;
		}
	}

	value lime_ma_bridge_node_init(value pNodeGraph, value pConfig)
	{
		ma_bridge_node_config bridgeNodeConfig;

		bridgeNodeConfig.nodeConfig = ma_node_config_init();
		bridgeNodeConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		bridgeNodeConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		bridgeNodeConfig.sizeInFrames = val_int(val_field(pConfig, val_id("sizeInFrames")));
		bridgeNodeConfig.prefillFrames = val_int(val_field(pConfig, val_id("prefillFrames")));
		bridgeNodeConfig.bypassOnUnderrun = val_bool(val_field(pConfig, val_id("bypassOnUnderrun")));

		ma_bridge_node *bridgeNode = new ma_bridge_node();

		if (ma_bridge_node_init((ma_node_graph *)val_data(pNodeGraph), &bridgeNodeConfig, NULL, bridgeNode) != MA_SUCCESS)
		{
			delete bridgeNode;

			return alloc_null();
		}

		return CFFIPointer(bridgeNode, gc_ma_bridge_node);
	}

	void lime_ma_bridge_node_uninit(value pBridgeNode)
	{
		ma_bridge_node *bridgeNode = (ma_bridge_node *)val_data(pBridgeNode);

		if (bridgeNode)
		{
			ma_bridge_node_uninit(bridgeNode, NULL);

			free_abstract(pBridgeNode);

			delete bridgeNode;
		}
	}

	value lime_ma_bridge_node_get_input_ring_buffer(value pBridgeNode)
	{
		return CFFIPointer(ma_bridge_node_get_input_ring_buffer((ma_bridge_node *)val_data(pBridgeNode)), NULL);
	}

	value lime_ma_bridge_node_get_output_ring_buffer(value pBridgeNode)
	{
		return CFFIPointer(ma_bridge_node_get_output_ring_buffer((ma_bridge_node *)val_data(pBridgeNode)), NULL);
	}

	void gc_ma_reverb_node(value handle)
	{
		ma_reverb_node *reverbNode = (ma_reverb_node *)val_data(handle);

		if (reverbNode)
		{
			ma_reverb_node_uninit(reverbNode, NULL);

			delete reverbNode;
		}
	}

	value lime_ma_reverb_node_init(value pNodeGraph, value pConfig)
	{
		ma_reverb_node_config reverbNodeConfig;

		reverbNodeConfig.nodeConfig = ma_node_config_init();
		reverbNodeConfig.channels = val_int(val_field(pConfig, val_id("channels")));
		reverbNodeConfig.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		reverbNodeConfig.roomSize = val_number(val_field(pConfig, val_id("roomSize")));
		reverbNodeConfig.damping = val_number(val_field(pConfig, val_id("damping")));
		reverbNodeConfig.width = val_number(val_field(pConfig, val_id("width")));
		reverbNodeConfig.wetVolume = val_number(val_field(pConfig, val_id("wetVolume")));
		reverbNodeConfig.dryVolume = val_number(val_field(pConfig, val_id("dryVolume")));
		reverbNodeConfig.mode = val_number(val_field(pConfig, val_id("mode")));

		ma_reverb_node *reverbNode = new ma_reverb_node();

		if (ma_reverb_node_init((ma_node_graph *)val_data(pNodeGraph), &reverbNodeConfig, NULL, reverbNode) != MA_SUCCESS)
		{
			delete reverbNode;

			return alloc_null();
		}

		return CFFIPointer(reverbNode, gc_ma_reverb_node);
	}

	void lime_ma_reverb_node_uninit(value pReverbNode)
	{
		ma_reverb_node *reverbNode = (ma_reverb_node *)val_data(pReverbNode);

		if (reverbNode)
		{
			ma_reverb_node_uninit(reverbNode, NULL);

			free_abstract(pReverbNode);

			delete reverbNode;
		}
	}

	void lime_ma_reverb_node_set_room_size(value pReverbNode, double value)
	{
		ma_reverb_node_set_room_size((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_room_size(value pReverbNode)
	{
		return ma_reverb_node_get_room_size((ma_reverb_node *)val_data(pReverbNode));
	}

	void lime_ma_reverb_node_set_damping(value pReverbNode, double value)
	{
		ma_reverb_node_set_damping((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_damping(value pReverbNode)
	{
		return ma_reverb_node_get_damping((ma_reverb_node *)val_data(pReverbNode));
	}

	void lime_ma_reverb_node_set_width(value pReverbNode, double value)
	{
		ma_reverb_node_set_width((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_width(value pReverbNode)
	{
		return ma_reverb_node_get_width((ma_reverb_node *)val_data(pReverbNode));
	}

	void lime_ma_reverb_node_set_wet(value pReverbNode, double value)
	{
		ma_reverb_node_set_wet((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_wet(value pReverbNode)
	{
		return ma_reverb_node_get_wet((ma_reverb_node *)val_data(pReverbNode));
	}

	void lime_ma_reverb_node_set_dry(value pReverbNode, double value)
	{
		ma_reverb_node_set_dry((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_dry(value pReverbNode)
	{
		return ma_reverb_node_get_dry((ma_reverb_node *)val_data(pReverbNode));
	}

	void lime_ma_reverb_node_set_mode(value pReverbNode, double value)
	{
		ma_reverb_node_set_mode((ma_reverb_node *)val_data(pReverbNode), value);
	}

	double lime_ma_reverb_node_get_mode(value pReverbNode)
	{
		return ma_reverb_node_get_mode((ma_reverb_node *)val_data(pReverbNode));
	}

	static const ma_uint32 MA_ENGINE_MAX_FADE_WAIT = 60;

	struct ma_engine_state : public ma_engine
	{
		std::mutex mixing;
		float tail[2] = {0.0f, 0.0f};
		float tailDecay = 0.0f;
		float level = 1.0f;
		float levelStep = 0.0f;
		std::atomic<float> levelTarget{1.0f};
		std::atomic<bool> silent{false};
		double delay = 0.0;
		void *limiter = NULL;
		std::atomic<ma_uint32> sequence{0};
		std::atomic<ma_uint32> callbacks{0};
		std::atomic<double> offset{0.0};
		std::atomic<double> mixed{0.0};
		std::atomic<double> period{0.0};
		std::atomic<ma_uint32> late{0};
		double lastBegun = 0.0;
		void *stream = NULL;
		int streamGlitches = 0;
		ma_device_config deviceConfig;

		~ma_engine_state()
		{
			if (limiter)
			{
				SDL_aligned_free(limiter);
			}
		}
	};

	static void ma_engine_state_prepare(ma_engine_state *state)
	{
		const float sampleRate = (float)ma_engine_get_sample_rate(state);

		state->tailDecay = std::exp(-1.0f / (sampleRate * 0.0015f));
		state->levelStep = 1.0f / (sampleRate * 0.008f);

#ifdef LIME_RUST
		if (ma_engine_get_channels(state) == 2)
		{
			state->limiter = SDL_aligned_alloc(16, lime_rust_limiter_size());

			if (state->limiter)
			{
				lime_rust_limiter_init(state->limiter, (uint32_t)sampleRate, 0.12f);

				state->delay = lime_rust_limiter_latency() / (double)sampleRate;
			}
		}
#endif
	}

	static void ma_engine_state_finish(ma_engine_state *state, float *pFrames, ma_uint32 frameCount)
	{
		const ma_uint32 channels = ma_engine_get_channels(state);

		if (channels == 2 && (state->tail[0] != 0.0f || state->tail[1] != 0.0f))
		{
			float left = state->tail[0];
			float right = state->tail[1];

			for (ma_uint32 i = 0; i < frameCount; i++)
			{
				pFrames[i * 2] += left;
				pFrames[i * 2 + 1] += right;
				left *= state->tailDecay;
				right *= state->tailDecay;
			}

			state->tail[0] = std::fabs(left) < 1e-6f ? 0.0f : left;
			state->tail[1] = std::fabs(right) < 1e-6f ? 0.0f : right;
		}

		const float target = state->levelTarget.load(std::memory_order_relaxed);

		if (state->level != 1.0f || target != 1.0f)
		{
			for (ma_uint32 i = 0; i < frameCount; i++)
			{
				state->level = state->level < target ? (std::min)(target, state->level + state->levelStep) : (std::max)(target, state->level - state->levelStep);

				for (ma_uint32 channel = 0; channel < channels; channel++)
				{
					pFrames[i * channels + channel] *= state->level;
				}
			}
		}

#ifdef LIME_RUST
		if (state->limiter)
		{
			lime_rust_limiter_process(state->limiter, pFrames, frameCount);
		}
#endif

		state->silent.store(target == 0.0f && state->level == 0.0f, std::memory_order_release);
	}

#ifdef LIME_RUST
	struct ma_sinc_owner
	{
		ma_sound *sound = NULL;
		double sampleRate = 0.0;
		double engineRate = 0.0;
	};

	static ma_result ma_sinc_get_heap_size(void *pUserData, const ma_resampler_config *pConfig, size_t *pHeapSizeInBytes)
	{
		if (pConfig->format != ma_format_f32 || pConfig->channels == 0)
		{
			return MA_INVALID_ARGS;
		}

		*pHeapSizeInBytes = lime_rust_resampler_size(pConfig->channels);

		return MA_SUCCESS;
	}

	static ma_result ma_sinc_init(void *pUserData, const ma_resampler_config *pConfig, void *pHeap, ma_resampling_backend **ppBackend)
	{
		*ppBackend = lime_rust_resampler_init(pHeap, pConfig->channels, pConfig->sampleRateIn, pConfig->sampleRateOut);

		return *ppBackend ? MA_SUCCESS : MA_INVALID_ARGS;
	}

	static void ma_sinc_uninit(void *pUserData, ma_resampling_backend *pBackend, const ma_allocation_callbacks *pAllocationCallbacks) {}

	static ma_result ma_sinc_process(void *pUserData, ma_resampling_backend *pBackend, const void *pFramesIn, ma_uint64 *pFrameCountIn, void *pFramesOut, ma_uint64 *pFrameCountOut)
	{
		uint64_t countIn = pFrameCountIn ? *pFrameCountIn : 0;
		uint64_t countOut = pFrameCountOut ? *pFrameCountOut : 0;

		lime_rust_resampler_process(pBackend, (const float *)pFramesIn, &countIn, (float *)pFramesOut, &countOut);

		if (pFrameCountIn)
		{
			*pFrameCountIn = countIn;
		}

		if (pFrameCountOut)
		{
			*pFrameCountOut = countOut;
		}

		return MA_SUCCESS;
	}

	static ma_result ma_sinc_set_rate(void *pUserData, ma_resampling_backend *pBackend, ma_uint32 sampleRateIn, ma_uint32 sampleRateOut)
	{
		const ma_sinc_owner *owner = (const ma_sinc_owner *)pUserData;

		if (owner && owner->sound && owner->sampleRate > 0.0 && owner->engineRate > 0.0)
		{
			const double pitch = (double)owner->sound->engineNode.oldPitch * owner->sound->engineNode.oldDopplerPitch;
			const double wanted = owner->sampleRate * pitch * 256.0;

			if (wanted >= 1.0 && wanted < 4.0e9)
			{
				return lime_rust_resampler_set_rate(pBackend, (uint32_t)(wanted + 0.5), (uint32_t)(owner->engineRate * 256.0)) ? MA_SUCCESS : MA_INVALID_ARGS;
			}
		}

		return lime_rust_resampler_set_rate(pBackend, sampleRateIn, sampleRateOut) ? MA_SUCCESS : MA_INVALID_ARGS;
	}

	static ma_uint64 ma_sinc_get_input_latency(void *pUserData, const ma_resampling_backend *pBackend)
	{
		return lime_rust_resampler_latency((void *)pBackend, 0);
	}

	static ma_uint64 ma_sinc_get_output_latency(void *pUserData, const ma_resampling_backend *pBackend)
	{
		return lime_rust_resampler_latency((void *)pBackend, 1);
	}

	static ma_result ma_sinc_reset(void *pUserData, ma_resampling_backend *pBackend)
	{
		lime_rust_resampler_reset(pBackend);

		return MA_SUCCESS;
	}

	static ma_resampling_backend_vtable ma_sinc_vtable = {ma_sinc_get_heap_size, ma_sinc_init, ma_sinc_uninit, ma_sinc_process, ma_sinc_set_rate, ma_sinc_get_input_latency, ma_sinc_get_output_latency, ma_sinc_reset};
#endif

	static double ma_engine_steady_seconds()
	{
		return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count();
	}

	static void ma_engine_state_advance(ma_engine_state *state, double begun, ma_uint32 frameCount)
	{
		const double sampleRate = (double)ma_engine_get_sample_rate(state);

		if (sampleRate <= 0.0)
		{
			return;
		}

		const double length = frameCount / sampleRate;
		const double mixed = (double)ma_engine_get_time_in_pcm_frames(state) / sampleRate;
		const double measured = mixed - begun;
		const ma_uint32 count = state->callbacks.load(std::memory_order_relaxed);
		const double current = state->offset.load(std::memory_order_relaxed);
		const double known = state->period.load(std::memory_order_relaxed);

		if (count == 0 || std::fabs(measured - current) > (std::max)(0.05, known * 4.0))
		{
			state->offset.store(measured, std::memory_order_relaxed);
			state->period.store(length, std::memory_order_relaxed);
			state->callbacks.store(1, std::memory_order_relaxed);
		}
		else
		{
			const double weight = (std::max)(1.0 / (count + 1.0), 1.0 - std::exp(-length / 0.4));

			state->offset.store(current + (measured - current) * weight, std::memory_order_relaxed);
			state->period.store(known + (length - known) * weight, std::memory_order_relaxed);
			state->callbacks.store(count + 1, std::memory_order_relaxed);
		}

		state->mixed.store(mixed, std::memory_order_relaxed);
	}

#if defined(ANDROID) && defined(MA_HAS_AAUDIO)
	typedef int32_t (*ma_aaudio_get_glitches_proc)(void *);

	static ma_aaudio_get_glitches_proc ma_aaudio_get_glitches()
	{
		static void *library = dlopen("libaaudio.so", RTLD_NOW);
		static ma_aaudio_get_glitches_proc proc = library ? (ma_aaudio_get_glitches_proc)dlsym(library, "AAudioStream_getXRunCount") : NULL;

		return proc;
	}
#endif

	static bool ma_engine_state_ask_device(ma_engine_state *state, ma_device *pDevice)
	{
#if defined(ANDROID) && defined(MA_HAS_AAUDIO)
		ma_context *pContext = ma_device_get_context(pDevice);
		ma_aaudio_get_glitches_proc getGlitches = ma_aaudio_get_glitches();

		if (!getGlitches || !pContext || pContext->pVTable != ma_device_backend_aaudio)
		{
			return false;
		}

		ma_device_state_aaudio *pDeviceState = ma_device_get_backend_state__aaudio(pDevice);

		if (!pDeviceState || !pDeviceState->pStreamPlayback)
		{
			return false;
		}

		const int count = (std::max)(0, (int)getGlitches(pDeviceState->pStreamPlayback));

		if (state->stream != (void *)pDeviceState->pStreamPlayback || count < state->streamGlitches)
		{
			state->stream = (void *)pDeviceState->pStreamPlayback;
			state->streamGlitches = 0;
		}

		if (count > state->streamGlitches)
		{
			state->late.fetch_add((ma_uint32)(count - state->streamGlitches), std::memory_order_relaxed);
			state->streamGlitches = count;
		}

		return true;
#else
		return false;
#endif
	}

	static void ma_engine_state_on_data(ma_device *pDevice, void *pFramesOut, const void *pFramesIn, ma_uint32 frameCount)
	{
		ma_engine_state *state = static_cast<ma_engine_state *>((ma_engine *)pDevice->pUserData);

		const double begun = ma_engine_steady_seconds();

		std::lock_guard<std::mutex> guard(state->mixing);

		if (!ma_engine_state_ask_device(state, pDevice) && state->lastBegun > 0.0 && pDevice->playback.internalSampleRate > 0)
		{
			const double buffered = pDevice->playback.internalPeriodSizeInFrames * (double)pDevice->playback.internalPeriods / pDevice->playback.internalSampleRate;

			if (begun - state->lastBegun > (std::max)(buffered, state->period.load(std::memory_order_relaxed)) + 0.002)
			{
				state->late.fetch_add(1, std::memory_order_relaxed);
			}
		}

		state->lastBegun = begun;

		state->sequence.fetch_add(1, std::memory_order_acq_rel);

		ma_engine_read_pcm_frames(state, pFramesOut, frameCount, NULL);

		ma_engine_state_finish(state, (float *)pFramesOut, frameCount);

		ma_engine_state_advance(state, begun, frameCount);

		state->sequence.fetch_add(1, std::memory_order_release);
	}

	void gc_ma_engine(value handle)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(handle));

		if (engine)
		{
			ma_engine_uninit(engine);

			delete engine;
		}
	}

	value lime_ma_engine_init(value pConfig)
	{
		ma_engine_config config = ma_engine_config_init();

		// Disable Fixed Sized Callback (For optimization)
		config.deviceConfig.noFixedSizedCallback = MA_TRUE;

		// Period Size In Frames Device Config
		config.deviceConfig.periodSizeInFrames = val_int(val_field(pConfig, val_id("periodSizeInFrames")));

		// Period Size In Milliseconds Device Config
		config.deviceConfig.periodSizeInMilliseconds = val_int(val_field(pConfig, val_id("periodSizeInMilliseconds")));

		// Periods Count Device Config
		config.deviceConfig.periods = val_int(val_field(pConfig, val_id("periods")));

		// Channel Mix Mode Config
		config.deviceConfig.playback.channelMixMode = (ma_channel_mix_mode)val_int(val_field(pConfig, val_id("channelMixMode")));

#ifdef MA_HAS_WASAPI
		// WASAPI Device Config
		config.deviceConfig.wasapi.usage = ma_wasapi_usage_games;
#endif

#ifdef MA_HAS_AAUDIO
		// AAudio Device Config
		config.deviceConfig.aaudio.usage = ma_aaudio_usage_game;
		config.deviceConfig.aaudio.contentType = ma_aaudio_content_type_sonification;
		config.deviceConfig.aaudio.performanceMode = ma_aaudio_performance_mode_low_latency;
		config.deviceConfig.aaudio.allowedCapturePolicy = ma_aaudio_allow_capture_by_all;
#endif

#ifdef LIME_MINIAUDIO_WITH_SDL3
		// Use the SDL3 Backend
		static ma_device_backend_config sdl3Backend = ma_device_backend_config_init(ma_device_backend_sdl3, NULL);
		config.deviceConfig.contextConfig.pBackends = &sdl3Backend;
		config.deviceConfig.contextConfig.backendCount = 1;
#endif

		// Thread Priority Device Context Config
		config.deviceConfig.contextConfig.threadPriority = ma_thread_priority_realtime;

#ifdef MA_HAS_COREAUDIO
		// CoreAudio Device Context Config
		config.deviceConfig.contextConfig.coreaudio.sessionCategory = ma_ios_session_category_playback;
		config.deviceConfig.contextConfig.coreaudio.sessionCategoryOptions = ma_ios_session_category_option_mix_with_others;
#endif

		config.pLog = (ma_log *)val_data(val_field(pConfig, val_id("pLog")));
		config.listenerCount = val_int(val_field(pConfig, val_id("listenerCount")));
		config.channels = val_int(val_field(pConfig, val_id("channels")));
		config.sampleRate = val_int(val_field(pConfig, val_id("sampleRate")));
		config.spatializationVolumeSmoothTimeInFrames = val_int(val_field(pConfig, val_id("spatializationVolumeSmoothTimeInFrames")));
		config.spatializationVolumeSmoothTimeInMilliseconds = val_int(val_field(pConfig, val_id("spatializationVolumeSmoothTimeInMilliseconds")));
		config.defaultVolumeSmoothTimeInFrames = val_int(val_field(pConfig, val_id("defaultVolumeSmoothTimeInFrames")));
		config.preMixStackSizeInBytes = val_int(val_field(pConfig, val_id("preMixStackSizeInBytes")));
		config.noAutoStart = val_bool(val_field(pConfig, val_id("noAutoStart")));
		config.noDevice = val_bool(val_field(pConfig, val_id("noDevice")));
		config.noClip = val_bool(val_field(pConfig, val_id("noClip")));

		const bool autoStart = !config.noAutoStart && !config.noDevice;
		const bool noClip = config.noClip;

		config.noAutoStart = MA_TRUE;

#ifdef LIME_RUST
		if (!config.noDevice && config.channels == 2)
		{
			config.noClip = MA_TRUE;
		}

		lime_rust_resampler_prepare();

		config.pitchResampling = ma_resampler_config_init(ma_format_f32, 0, 0, 0, ma_resample_algorithm_custom);
		config.pitchResampling.pBackendVTable = &ma_sinc_vtable;
		config.pitchResampling.pBackendUserData = NULL;
#endif

#if defined(ANDROID) && defined(MA_HAS_AAUDIO)
		ma_aaudio_get_glitches();
#endif

		ma_engine_state *engine = new ma_engine_state();

		if (ma_engine_init(&config, engine) != MA_SUCCESS)
		{
			delete engine;

			return alloc_null();
		}

		ma_engine_state_prepare(engine);

#ifdef LIME_RUST
		if (engine->limiter && noClip)
		{
			lime_rust_limiter_set(engine->limiter, 0, 0.0f);
		}
#endif

		ma_device *device = ma_engine_get_device(engine);

		if (device)
		{
			device->onData = ma_engine_state_on_data;

			engine->deviceConfig = config.deviceConfig;
			engine->deviceConfig.pUserData = (ma_engine *)engine;
			engine->deviceConfig.playback.channels = device->playback.channels;
			engine->deviceConfig.sampleRate = device->sampleRate;
			engine->deviceConfig.contextConfig.pLog = config.pLog;
		}

		if (autoStart && ma_engine_start(engine) != MA_SUCCESS)
		{
			ma_engine_uninit(engine);

			delete engine;

			return alloc_null();
		}

#if defined(IPHONE) && defined(MA_HAS_COREAUDIO)
		AVAudioSession *pAudioSession = [AVAudioSession sharedInstance];

		NSError *pError = nil;

		if (@available(iOS 17.0, *))
		{
			if (![pAudioSession setPrefersInterruptionOnRouteDisconnect:false error:&pError])
			{
				ma_log_post_nserror__coreaudio(ma_engine_get_log(engine), MA_LOG_LEVEL_WARNING, "AVAudioSession setPrefersInterruptionOnRouteDisconnect(false)", pError);
				ma_log_post_audio_session__coreaudio(ma_engine_get_log(engine));
			}
			else
			{
				ma_log_postf(ma_engine_get_log(engine), MA_LOG_LEVEL_DEBUG, "[Core Audio] AVAudioSession setPrefersInterruptionOnRouteDisconnect(false) succeeded.");
			}
		}

		if (@available(iOS 14.5, *))
		{
			pError = nil;

			if (![pAudioSession setPrefersNoInterruptionsFromSystemAlerts:true error:&pError])
			{
				ma_log_post_nserror__coreaudio(ma_engine_get_log(engine), MA_LOG_LEVEL_WARNING, "AVAudioSession setPrefersNoInterruptionsFromSystemAlerts(true)", pError);
				ma_log_post_audio_session__coreaudio(ma_engine_get_log(engine));
			}
			else
			{
				ma_log_postf(ma_engine_get_log(engine), MA_LOG_LEVEL_DEBUG, "[Core Audio] AVAudioSession setPrefersNoInterruptionsFromSystemAlerts(true) succeeded.");
			}
		}
#endif

		return CFFIPointer((ma_engine *)engine, gc_ma_engine);
	}

	void lime_ma_engine_uninit(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		if (engine)
		{
			ma_engine_uninit(engine);

			free_abstract(pEngine);

			delete engine;
		}
	}

	value lime_ma_engine_read_pcm_frames(value pEngine, value pFrames, value frameCount)
	{
		ma_uint64 framesRead = 0;

		ma_engine_read_pcm_frames((ma_engine *)val_data(pEngine), (void *)val_data(pFrames), (ma_uint64)val_int64(frameCount), &framesRead);

		return alloc_int64(framesRead);
	}

	value lime_ma_engine_get_node_graph(value pEngine)
	{
		return CFFIPointer(ma_engine_get_node_graph((ma_engine *)val_data(pEngine)), NULL);
	}

	value lime_ma_engine_get_log(value pEngine)
	{
		return CFFIPointer(ma_engine_get_log((ma_engine *)val_data(pEngine)), NULL);
	}

	value lime_ma_engine_get_endpoint(value pEngine)
	{
		return CFFIPointer(ma_engine_get_endpoint((ma_engine *)val_data(pEngine)), NULL);
	}

	value lime_ma_engine_get_time_in_pcm_frames(value pEngine)
	{
		return alloc_int64(ma_engine_get_time_in_pcm_frames((ma_engine *)val_data(pEngine)));
	}

	value lime_ma_engine_get_time_in_milliseconds(value pEngine)
	{
		return alloc_int64(ma_engine_get_time_in_milliseconds((ma_engine *)val_data(pEngine)));
	}

	int lime_ma_engine_set_time_in_pcm_frames(value pEngine, value globalTime)
	{
		return ma_engine_set_time_in_pcm_frames((ma_engine *)val_data(pEngine), (ma_uint64)val_int64(globalTime));
	}

	int lime_ma_engine_set_time_in_milliseconds(value pEngine, value globalTime)
	{
		return ma_engine_set_time_in_milliseconds((ma_engine *)val_data(pEngine), (ma_uint64)val_int64(globalTime));
	}

	int lime_ma_engine_get_channels(value pEngine)
	{
		return ma_engine_get_channels((ma_engine *)val_data(pEngine));
	}

	int lime_ma_engine_get_sample_rate(value pEngine)
	{
		return ma_engine_get_sample_rate((ma_engine *)val_data(pEngine));
	}

	double lime_ma_engine_get_latency(value pEngine)
	{
		ma_device *device = ma_engine_get_device((ma_engine *)val_data(pEngine));

		if (device == NULL || device->playback.internalSampleRate == 0)
		{
			return 0;
		}

		return (double)(ma_device_get_period_size_in_frames(device) * 1000.0 / device->playback.internalSampleRate);
	}

	static void ma_engine_state_wake(ma_engine_state *engine)
	{
		std::lock_guard<std::mutex> guard(engine->mixing);

		if (ma_device *device = ma_engine_get_device(engine))
		{
			if (!ma_device_is_started(device))
			{
				engine->level = 0.0f;
				engine->lastBegun = 0.0;
			}
		}

		engine->levelTarget.store(1.0f, std::memory_order_relaxed);
	}

	static void ma_engine_state_sleep(ma_engine_state *engine)
	{
		ma_device *device = ma_engine_get_device(engine);

		if (!device || !ma_device_is_started(device) || engine->callbacks.load(std::memory_order_relaxed) == 0)
		{
			return;
		}

		engine->silent.store(false, std::memory_order_relaxed);
		engine->levelTarget.store(0.0f, std::memory_order_relaxed);

		for (ma_uint32 waited = 0; waited < MA_ENGINE_MAX_FADE_WAIT && !engine->silent.load(std::memory_order_acquire); waited += 2)
		{
			SDL_Delay(2);
		}

		if (device->playback.internalSampleRate > 0)
		{
			SDL_Delay((std::min)(MA_ENGINE_MAX_FADE_WAIT, ma_device_get_period_size_in_frames(device) * 2000 / device->playback.internalSampleRate));
		}
	}

	int lime_ma_engine_start(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		if (!engine)
		{
			return MA_INVALID_ARGS;
		}

		ma_engine_state_wake(engine);

		return ma_engine_start(engine);
	}

	int lime_ma_engine_stop(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		if (!engine)
		{
			return MA_INVALID_ARGS;
		}

		ma_engine_state_sleep(engine);

		return ma_engine_stop(engine);
	}

	int lime_ma_engine_get_glitches(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		return engine ? (int)engine->late.load(std::memory_order_relaxed) : 0;
	}

	bool lime_ma_engine_set_period(value pEngine, int milliseconds)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		ma_device *device = engine ? ma_engine_get_device(engine) : NULL;

		if (!device || milliseconds <= 0)
		{
			return false;
		}

		const bool started = ma_device_is_started(device);
		const bool sharesLog = engine->pLog == ma_device_get_log(device);

		ma_engine_state_sleep(engine);

		ma_device_uninit(device);

		const ma_uint32 previous = engine->deviceConfig.periodSizeInMilliseconds;

		engine->deviceConfig.periodSizeInFrames = 0;
		engine->deviceConfig.periodSizeInMilliseconds = (ma_uint32)milliseconds;

		bool opened = ma_device_init(&engine->deviceConfig, device) == MA_SUCCESS;
		bool changed = opened;

		if (!opened)
		{
			engine->deviceConfig.periodSizeInMilliseconds = previous;

			opened = ma_device_init(&engine->deviceConfig, device) == MA_SUCCESS;
		}

		if (!opened)
		{
			return false;
		}

		device->onData = ma_engine_state_on_data;

		if (sharesLog)
		{
			engine->pLog = ma_device_get_log(device);
		}

		{
			std::lock_guard<std::mutex> guard(engine->mixing);

			engine->callbacks.store(0, std::memory_order_relaxed);
			engine->level = 0.0f;
			engine->lastBegun = 0.0;
			engine->stream = NULL;
			engine->levelTarget.store(1.0f, std::memory_order_relaxed);
		}

		if (started)
		{
			ma_device_start(device);
		}

		return changed;
	}

	void lime_ma_engine_set_limiter(value pEngine, bool enabled, double ceiling)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

#ifdef LIME_RUST
		if (engine && engine->limiter)
		{
			std::lock_guard<std::mutex> guard(engine->mixing);

			lime_rust_limiter_set(engine->limiter, enabled ? 1 : 2, (float)ceiling);
		}
#endif
	}

	double lime_ma_engine_get_limiter_gain(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

#ifdef LIME_RUST
		if (engine && engine->limiter)
		{
			std::lock_guard<std::mutex> guard(engine->mixing);

			return lime_rust_limiter_gain(engine->limiter);
		}
#endif

		return 1.0;
	}

	double lime_ma_engine_get_output_peak(value pEngine)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

#ifdef LIME_RUST
		if (engine && engine->limiter)
		{
			std::lock_guard<std::mutex> guard(engine->mixing);

			return lime_rust_limiter_peak(engine->limiter);
		}
#endif

		return 0.0;
	}

	int lime_ma_engine_set_volume(value pEngine, double volume)
	{
		return ma_engine_set_volume((ma_engine *)val_data(pEngine), volume);
	}

	double lime_ma_engine_get_volume(value pEngine)
	{
		return ma_engine_get_volume((ma_engine *)val_data(pEngine));
	}

	int lime_ma_engine_set_gain_db(value pEngine, double gainDB)
	{
		return ma_engine_set_gain_db((ma_engine *)val_data(pEngine), gainDB);
	}

	double lime_ma_engine_get_gain_db(value pEngine)
	{
		return ma_engine_get_gain_db((ma_engine *)val_data(pEngine));
	}

	int lime_ma_engine_get_listener_count(value pEngine)
	{
		return ma_engine_get_listener_count((ma_engine *)val_data(pEngine));
	}

	int lime_ma_engine_find_closest_listener(value pEngine, double absolutePosX, double absolutePosY, double absolutePosZ)
	{
		return ma_engine_find_closest_listener((ma_engine *)val_data(pEngine), absolutePosX, absolutePosY, absolutePosZ);
	}

	void lime_ma_engine_listener_set_position(value pEngine, int listenerIndex, double x, double y, double z)
	{
		ma_engine_listener_set_position((ma_engine *)val_data(pEngine), listenerIndex, x, y, z);
	}

	value lime_ma_engine_listener_get_position(value pEngine, int listenerIndex)
	{
		return alloc_ma_vec3f(ma_engine_listener_get_position((ma_engine *)val_data(pEngine), listenerIndex));
	}

	void lime_ma_engine_listener_set_direction(value pEngine, int listenerIndex, double x, double y, double z)
	{
		ma_engine_listener_set_direction((ma_engine *)val_data(pEngine), listenerIndex, x, y, z);
	}

	value lime_ma_engine_listener_get_direction(value pEngine, int listenerIndex)
	{
		return alloc_ma_vec3f(ma_engine_listener_get_direction((ma_engine *)val_data(pEngine), listenerIndex));
	}

	void lime_ma_engine_listener_set_velocity(value pEngine, int listenerIndex, double x, double y, double z)
	{
		ma_engine_listener_set_velocity((ma_engine *)val_data(pEngine), listenerIndex, x, y, z);
	}

	value lime_ma_engine_listener_get_velocity(value pEngine, int listenerIndex)
	{
		return alloc_ma_vec3f(ma_engine_listener_get_velocity((ma_engine *)val_data(pEngine), listenerIndex));
	}

	void lime_ma_engine_listener_set_cone(value pEngine, int listenerIndex, double innerAngleInRadians, double outerAngleInRadians, double outerGain)
	{
		ma_engine_listener_set_cone((ma_engine *)val_data(pEngine), listenerIndex, innerAngleInRadians, outerAngleInRadians, outerGain);
	}

	value lime_ma_engine_listener_get_cone(value pEngine, int listenerIndex)
	{
		ma_vec3f result;

		ma_engine_listener_get_cone((ma_engine *)val_data(pEngine), listenerIndex, &(result.x), &(result.y), &(result.z));

		return alloc_ma_vec3f(result);
	}

	void lime_ma_engine_listener_set_world_up(value pEngine, int listenerIndex, double x, double y, double z)
	{
		ma_engine_listener_set_world_up((ma_engine *)val_data(pEngine), listenerIndex, x, y, z);
	}

	value lime_ma_engine_listener_get_world_up(value pEngine, int listenerIndex)
	{
		return alloc_ma_vec3f(ma_engine_listener_get_world_up((ma_engine *)val_data(pEngine), listenerIndex));
	}

	void lime_ma_engine_listener_set_enabled(value pEngine, int listenerIndex, bool isEnabled)
	{
		ma_engine_listener_set_enabled((ma_engine *)val_data(pEngine), listenerIndex, isEnabled);
	}

	bool lime_ma_engine_listener_is_enabled(value pEngine, int listenerIndex)
	{
		return ma_engine_listener_is_enabled((ma_engine *)val_data(pEngine), listenerIndex);
	}

	struct ma_sound_tap_list
	{
		ma_spinlock lock;
		ma_audio_ring_buffer *ringBuffers[8];
		ma_uint32 count;
	};

	static const ma_uint32 MA_SOUND_JOIN_FRAMES = 128;

	struct ma_sound_notifications_data
	{
		ma_gc_root_state *atEnd;
		ma_sound_tap_list preTaps;
		ma_sound_tap_list postTaps;
		ma_uint32 sampleRate = 0;
		ma_uint32 startSequence = 0;
		double startSeconds = 0.0;
		double anchorSeconds = 0.0;
		double anchorMixed = 0.0;
		bool anchored = false;
		bool joining = false;
		ma_uint32 joined = MA_SOUND_JOIN_FRAMES;
		float last[2] = {0.0f, 0.0f};
		float from[2] = {0.0f, 0.0f};
#ifdef LIME_RUST
		ma_sinc_owner resampler;
#endif
	};

	static void ma_sound_tap_list_write(ma_sound_tap_list *tapList, const float *pFrames, ma_uint64 frameCount)
	{
		ma_spinlock_lock(&tapList->lock);

		for (ma_uint32 i = 0; i < tapList->count; i++)
		{
			ma_uint32 framesWritten = 0;

			ma_audio_ring_buffer_write_pcm_frames(tapList->ringBuffers[i], (void *)pFrames, (ma_uint32)frameCount, &framesWritten);
		}

		ma_spinlock_unlock(&tapList->lock);
	}

	static bool ma_sound_tap_list_add(ma_sound_tap_list *tapList, ma_audio_ring_buffer *ringBuffer)
	{
		bool added = false;

		ma_spinlock_lock(&tapList->lock);

		for (ma_uint32 i = 0; i < tapList->count; i++)
		{
			if (tapList->ringBuffers[i] == ringBuffer)
			{
				added = true;

				break;
			}
		}

		if (!added && tapList->count < 8)
		{
			tapList->ringBuffers[tapList->count++] = ringBuffer;

			added = true;
		}

		ma_spinlock_unlock(&tapList->lock);

		return added;
	}

	static ma_uint32 ma_sound_tap_list_remove(ma_sound_tap_list *tapList, ma_audio_ring_buffer *ringBuffer)
	{
		ma_spinlock_lock(&tapList->lock);

		for (ma_uint32 i = 0; i < tapList->count; i++)
		{
			if (tapList->ringBuffers[i] == ringBuffer)
			{
				tapList->ringBuffers[i] = tapList->ringBuffers[--tapList->count];

				break;
			}
		}

		ma_uint32 count = tapList->count;

		ma_spinlock_unlock(&tapList->lock);

		return count;
	}

	struct ma_sound_on_at_end_job
	{
		ma_gc_root_state *state;
		ma_sound *pSound;
	};

	static void ma_sound_notifications_on_at_end_job_run(void *data)
	{
		ma_sound_on_at_end_job *job = (ma_sound_on_at_end_job *)data;

		if (job->state->root)
		{
			value callback = job->state->root->get();

			if (callback != NULL && !val_is_null(callback))
			{
				val_call0(callback);
			}
		}

		ma_gc_root_state_release(job->state);

		SDL_free(job);
	}

	void ma_sound_notifications_on_at_end(void *pUserData, ma_sound *pSound)
	{
		ma_sound_notifications_data *data = (ma_sound_notifications_data *)pUserData;

		if (!data || !data->atEnd)
		{
			return;
		}

		ma_sound_on_at_end_job *job = (ma_sound_on_at_end_job *)SDL_malloc(sizeof(ma_sound_on_at_end_job));

		if (!job)
		{
			return;
		}

		SDL_AddAtomicInt(&data->atEnd->refCount, 1);

		job->state = data->atEnd;
		job->pSound = pSound;

		if (!SDL_RunOnMainThread(ma_sound_notifications_on_at_end_job_run, job, false))
		{
			ma_gc_root_state_release(job->state);

			SDL_free(job);
		}
	}

	void ma_sound_notifications_on_pre_process(void *pUserData, ma_sound *pSound, float *pFrames, ma_uint64 frameCount)
	{
		ma_sound_notifications_data *data = (ma_sound_notifications_data *)pUserData;

		if (data)
		{
			ma_sound_tap_list_write(&data->preTaps, pFrames, frameCount);
		}
	}

	static void ma_sound_join(ma_sound_notifications_data *data, float *pFrames, ma_uint64 frameCount)
	{
		if (data->joining)
		{
			data->joining = false;
			data->joined = 0;
			data->from[0] = data->last[0];
			data->from[1] = data->last[1];
		}

		for (ma_uint64 i = 0; i < frameCount && data->joined < MA_SOUND_JOIN_FRAMES; i++)
		{
			const float place = ++data->joined / (float)MA_SOUND_JOIN_FRAMES;
			const float weight = place * place * (3.0f - 2.0f * place);

			pFrames[i * 2] = data->from[0] + (pFrames[i * 2] - data->from[0]) * weight;
			pFrames[i * 2 + 1] = data->from[1] + (pFrames[i * 2 + 1] - data->from[1]) * weight;
		}

		data->last[0] = pFrames[frameCount * 2 - 2];
		data->last[1] = pFrames[frameCount * 2 - 1];
	}

	void ma_sound_notifications_on_process(void *pUserData, ma_sound *pSound, float *pFrames, ma_uint64 frameCount)
	{
		ma_sound_notifications_data *data = (ma_sound_notifications_data *)pUserData;

		if (!data || frameCount == 0)
		{
			return;
		}

		if (ma_node_get_output_channels(pSound, 0) == 2)
		{
			ma_sound_join(data, pFrames, frameCount);
		}

		if (data->postTaps.count > 0)
		{
			ma_sound_tap_list_write(&data->postTaps, pFrames, frameCount);
		}
	}

	static void ma_sound_settle(ma_sound *sound, ma_sound_notifications_data *data)
	{
		ma_engine_node *node = &sound->engineNode;

		if (node->volumeSmoothTimeInPCMFrames > 0)
		{
			const float volume = ma_atomic_float_get(&node->volume);

			ma_gainer_set_gain(&node->volumeGainer, volume);

			node->volumeGainer.t = node->volumeGainer.config.smoothTimeInFrames;
			node->oldVolume = volume;
		}

		ma_uint64 cursor = 0;

		data->joining = ma_sound_get_cursor_in_pcm_frames(sound, &cursor) == MA_SUCCESS && cursor > 0;
		data->joined = MA_SOUND_JOIN_FRAMES;
		data->last[0] = data->last[1] = 0.0f;
	}

	static ma_result ma_sound_begin(ma_sound *sound, ma_sound_notifications_data *data)
	{
		if (data && !ma_sound_is_playing(sound))
		{
			if (ma_sound_at_end(sound))
			{
				const ma_result result = ma_sound_start(sound);

				ma_sound_settle(sound, data);

				return result;
			}

			ma_sound_settle(sound, data);
		}

		return ma_sound_start(sound);
	}

	static ma_result ma_sound_finish(ma_sound *sound)
	{
		if (!sound)
		{
			return MA_INVALID_ARGS;
		}

		ma_engine_state *engine = static_cast<ma_engine_state *>(ma_sound_get_engine(sound));
		ma_sound_notifications_data *data = (ma_sound_notifications_data *)sound->notifications.pUserData;

		if (!engine || !data)
		{
			return ma_sound_stop(sound);
		}

		std::lock_guard<std::mutex> guard(engine->mixing);

		if (ma_sound_is_playing(sound) && !ma_sound_at_end(sound))
		{
			const ma_node_base *base = (const ma_node_base *)sound;

			if (base->outputBusCount > 0 && ma_atomic_load_ptr(&base->pOutputBuses[0].pInputNode) == ma_engine_get_endpoint(engine))
			{
				const float volume = ma_engine_get_volume(engine);

				for (int channel = 0; channel < 2; channel++)
				{
					engine->tail[channel] = (std::max)(-2.0f, (std::min)(2.0f, engine->tail[channel] + data->last[channel] * volume));
				}
			}
		}

		data->last[0] = data->last[1] = 0.0f;

		return ma_sound_stop(sound);
	}

	void gc_ma_sound(value handle)
	{
		ma_sound *sound = (ma_sound *)val_data(handle);

		if (sound)
		{
			ma_sound_notifications_data *data = (ma_sound_notifications_data *)sound->notifications.pUserData;

			ma_sound_uninit(sound);

			if (data)
			{
				ma_gc_root_state_detach(data->atEnd);

				delete data;
			}

			delete sound;
		}
	}

	value lime_ma_sound_init(value pEngine, value pConfig)
	{
		ma_engine *engine = (ma_engine *)val_data(pEngine);

		if (!engine)
		{
			return alloc_null();
		}

		ma_sound_config config = ma_sound_config_init(engine);

		config.pDataSource = (ma_data_source *)val_data(val_field(pConfig, val_id("pDataSource")));
		config.pInitialAttachment = (ma_node *)val_data(val_field(pConfig, val_id("pInitialAttachment")));
		config.initialAttachmentInputBusIndex = val_int(val_field(pConfig, val_id("initialAttachmentInputBusIndex")));
		config.flags = val_int(val_field(pConfig, val_id("flags")));
		config.volumeSmoothTimeInPCMFrames = val_int(val_field(pConfig, val_id("volumeSmoothTimeInPCMFrames")));
		config.initialSeekPointInPCMFrames = (ma_uint64)val_int64(val_field(pConfig, val_id("initialSeekPointInPCMFrames")));

		value rangeBegInPCMFrames = val_field(pConfig, val_id("rangeBegInPCMFrames"));
		value rangeEndInPCMFrames = val_field(pConfig, val_id("rangeEndInPCMFrames"));
		value loopPointBegInPCMFrames = val_field(pConfig, val_id("loopPointBegInPCMFrames"));
		value loopPointEndInPCMFrames = val_field(pConfig, val_id("loopPointEndInPCMFrames"));

		config.rangeBegInPCMFrames = (ma_uint64)val_int64(rangeBegInPCMFrames);
		config.rangeEndInPCMFrames = val_is_null(rangeEndInPCMFrames) ? ~((ma_uint64)0) : (ma_uint64)val_int64(rangeEndInPCMFrames);
		config.loopPointBegInPCMFrames = (ma_uint64)val_int64(loopPointBegInPCMFrames);
		config.loopPointEndInPCMFrames = val_is_null(loopPointEndInPCMFrames) ? ~((ma_uint64)0) : (ma_uint64)val_int64(loopPointEndInPCMFrames);

		value pNotifications = val_field(pConfig, val_id("pNotifications"));

		ma_sound_notifications notifications = ma_sound_notifications_init();

		ma_sound_notifications_data *data = new ma_sound_notifications_data();

		if (!val_is_null(pNotifications))
		{
			value onAtEnd = val_field(pNotifications, val_id("onAtEnd"));

			if (!val_is_null(onAtEnd))
			{
				notifications.onAtEnd = ma_sound_notifications_on_at_end;

				data->atEnd = new ma_gc_root_state();

				SDL_SetAtomicInt(&data->atEnd->refCount, 1);

				data->atEnd->root = new AutoGCRoot(onAtEnd);
			}
		}

		notifications.onProcess = ma_sound_notifications_on_process;
		notifications.pUserData = data;

		config.pNotifications = &notifications;

		ma_sound *sound = new ma_sound();

		ma_result result = ma_sound_init_ex(engine, &config, sound);

		if (result != MA_SUCCESS)
		{
			if (data)
			{
				ma_gc_root_state_detach(data->atEnd);

				delete data;
			}

			delete sound;

			return alloc_null();
		}

#ifdef LIME_RUST
		data->resampler.sampleRate = sound->engineNode.sampleRate;
		data->resampler.engineRate = ma_engine_get_sample_rate(engine);
		data->resampler.sound = sound;

		if (sound->engineNode.resampler.pBackendVTable == &ma_sinc_vtable)
		{
			sound->engineNode.resampler.pBackendUserData = &data->resampler;
		}
#endif

		return CFFIPointer(sound, gc_ma_sound);
	}

	void lime_ma_sound_uninit(value pSound)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		if (sound)
		{
			ma_sound_notifications_data *data = (ma_sound_notifications_data *)sound->notifications.pUserData;

			ma_sound_uninit(sound);

			if (data)
			{
				ma_gc_root_state_detach(data->atEnd);

				delete data;
			}

			free_abstract(pSound);

			delete sound;
		}
	}

	bool lime_ma_sound_add_tap(value pSound, value pRingBuffer, bool isPost)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		ma_audio_ring_buffer *ringBuffer = (ma_audio_ring_buffer *)val_data(pRingBuffer);

		if (!sound || !ringBuffer)
		{
			return false;
		}

		ma_sound_notifications_data *data = (ma_sound_notifications_data *)sound->notifications.pUserData;

		if (!data || !ma_sound_tap_list_add(isPost ? &data->postTaps : &data->preTaps, ringBuffer))
		{
			return false;
		}

		if (!isPost)
		{
			sound->notifications.onPreProcess = ma_sound_notifications_on_pre_process;
		}

		return true;
	}

	void lime_ma_sound_remove_tap(value pSound, value pRingBuffer, bool isPost)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		ma_audio_ring_buffer *ringBuffer = (ma_audio_ring_buffer *)val_data(pRingBuffer);

		if (!sound || !ringBuffer)
		{
			return;
		}

		ma_sound_notifications_data *data = (ma_sound_notifications_data *)sound->notifications.pUserData;

		if (!data)
		{
			return;
		}

		if (ma_sound_tap_list_remove(isPost ? &data->postTaps : &data->preTaps, ringBuffer) == 0 && !isPost)
		{
			sound->notifications.onPreProcess = NULL;
		}
	}

	value lime_ma_sound_get_engine(value pSound)
	{
		return CFFIPointer(ma_sound_get_engine((ma_sound *)val_data(pSound)), NULL);
	}

	value lime_ma_sound_get_data_source(value pSound)
	{
		return CFFIPointer(ma_sound_get_data_source((ma_sound *)val_data(pSound)), NULL);
	}

	static ma_sound_notifications_data *ma_sound_get_state(ma_sound *sound)
	{
		return sound && sound->pDataSource ? (ma_sound_notifications_data *)sound->notifications.pUserData : NULL;
	}

	static ma_uint32 ma_sound_get_source_rate(ma_sound *sound, ma_sound_notifications_data *data)
	{
		if (data->sampleRate == 0)
		{
			ma_format format;
			ma_uint32 channels;
			ma_uint32 sampleRate = 0;

			if (ma_sound_get_data_format(sound, &format, &channels, &sampleRate, NULL, 0) == MA_SUCCESS)
			{
				data->sampleRate = sampleRate;
			}
		}

		return data->sampleRate;
	}

	static double ma_sound_get_exact_cursor(ma_sound *sound, ma_sound_notifications_data *data)
	{
		const ma_uint32 sampleRate = ma_sound_get_source_rate(sound, data);

		ma_uint64 cursor = 0;

		if (sampleRate == 0 || ma_sound_get_cursor_in_pcm_frames(sound, &cursor) != MA_SUCCESS)
		{
			return 0.0;
		}

#ifdef LIME_RUST
		const ma_resampler *resampler = &sound->engineNode.resampler;

		if (resampler->pBackendVTable == &ma_sinc_vtable && resampler->pBackend && ma_atomic_load_64(&sound->seekTarget) == MA_SEEK_TARGET_NONE)
		{
			const ma_uint64 ahead = lime_rust_resampler_ahead(resampler->pBackend);

			cursor -= (std::min)(ahead, cursor);
		}
#endif

		return (double)cursor / sampleRate;
	}

	static void ma_sound_reset_clock(ma_sound *sound)
	{
		ma_sound_notifications_data *data = ma_sound_get_state(sound);

		if (data)
		{
			data->anchored = false;
			data->startSequence = static_cast<ma_engine_state *>(ma_sound_get_engine(sound))->sequence.load(std::memory_order_acquire);
			data->startSeconds = ma_sound_get_exact_cursor(sound, data);
		}
	}

	int lime_ma_sound_start(value pSound)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		if (!sound)
		{
			return MA_INVALID_ARGS;
		}

		ma_result result;

		{
			std::lock_guard<std::mutex> guard(static_cast<ma_engine_state *>(ma_sound_get_engine(sound))->mixing);

			result = ma_sound_begin(sound, ma_sound_get_state(sound));
		}

		ma_sound_reset_clock(sound);

		return result;
	}

	int lime_ma_sound_stop(value pSound)
	{
		return ma_sound_finish((ma_sound *)val_data(pSound));
	}

	void lime_ma_engine_apply_together(value pEngine, value pSounds, value pSeconds, value pStarts, value pLeader)
	{
		ma_engine_state *engine = static_cast<ma_engine_state *>((ma_engine *)val_data(pEngine));

		if (!engine)
		{
			return;
		}

		const int count = val_array_size(pSounds);

		ma_sound *leader = val_is_null(pLeader) ? NULL : (ma_sound *)val_data(pLeader);

		std::vector<ma_sound *> sounds(count);
		std::vector<double> seconds(count);
		std::vector<int> starts(count);

		for (int i = 0; i < count; i++)
		{
			sounds[i] = (ma_sound *)val_data(val_array_i(pSounds, i));
			seconds[i] = val_number(val_array_i(pSeconds, i));
			starts[i] = val_int(val_array_i(pStarts, i));
		}

		{
			std::lock_guard<std::mutex> guard(engine->mixing);

			ma_sound_notifications_data *leaderData = ma_sound_get_state(leader);

			const double position = leaderData ? ma_sound_get_exact_cursor(leader, leaderData) : -1.0;

			for (int i = 0; i < count; i++)
			{
				ma_sound_notifications_data *data = ma_sound_get_state(sounds[i]);

				if (!data)
				{
					continue;
				}

				const double target = position >= 0.0 && sounds[i] != leader ? position + seconds[i] : seconds[i];
				const ma_uint32 sampleRate = ma_sound_get_source_rate(sounds[i], data);

				if (target >= 0.0 && sampleRate > 0)
				{
					ma_sound_seek_to_pcm_frame(sounds[i], (ma_uint64)(target * sampleRate + 0.5));

					data->joining = true;
				}

				if (starts[i])
				{
					ma_sound_begin(sounds[i], data);
				}

				ma_sound_reset_clock(sounds[i]);
			}
		}
	}

	double lime_ma_sound_get_smooth_cursor_in_seconds(value pSound)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);
		ma_sound_notifications_data *data = ma_sound_get_state(sound);

		if (!data)
		{
			return 0.0;
		}

		ma_engine_state *engine = static_cast<ma_engine_state *>(ma_sound_get_engine(sound));

		const double exact = ma_sound_get_exact_cursor(sound, data);

		if (!ma_sound_is_playing(sound) || engine->callbacks.load(std::memory_order_relaxed) == 0 || ma_atomic_load_64(&sound->seekTarget) != MA_SEEK_TARGET_NONE)
		{
			return exact;
		}

		const ma_uint32 before = engine->sequence.load(std::memory_order_acquire);

		if ((before & 1) == 0)
		{
			const double cursor = ma_sound_get_exact_cursor(sound, data);
			const double mixed = engine->mixed.load(std::memory_order_relaxed);

			std::atomic_thread_fence(std::memory_order_acquire);

			if (engine->sequence.load(std::memory_order_relaxed) == before)
			{
				if (before - data->startSequence < 2)
				{
					return exact;
				}

				data->anchorSeconds = cursor;
				data->anchorMixed = mixed;
				data->anchored = true;
			}
		}

		if (!data->anchored)
		{
			return exact;
		}

		const double period = engine->period.load(std::memory_order_relaxed);
		const double now = ma_engine_steady_seconds() + engine->offset.load(std::memory_order_relaxed) - period * 0.5 - engine->delay;
		const double reach = (std::max)(period * 2.0, 0.02);
		const double latest = engine->mixed.load(std::memory_order_relaxed);
		const double passed = (std::max)(latest - reach, (std::min)(now, latest + reach)) - data->anchorMixed;
		const double position = data->anchorSeconds + passed * ma_sound_get_pitch(sound);

		return data->anchorSeconds >= data->startSeconds ? (std::max)(position, data->startSeconds) : (std::max)(position, 0.0);
	}

	int lime_ma_sound_stop_with_fade_in_pcm_frames(value pSound, value fadeLength)
	{
		return ma_sound_stop_with_fade_in_pcm_frames((ma_sound *)val_data(pSound), (ma_uint64)val_int64(fadeLength));
	}

	int lime_ma_sound_stop_with_fade_in_milliseconds(value pSound, value fadeLength)
	{
		return ma_sound_stop_with_fade_in_milliseconds((ma_sound *)val_data(pSound), (ma_uint64)val_int64(fadeLength));
	}

	void lime_ma_sound_reset_start_time(value pSound)
	{
		ma_sound_reset_start_time((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_reset_stop_time(value pSound)
	{
		ma_sound_reset_stop_time((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_reset_fade(value pSound)
	{
		ma_sound_reset_fade((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_reset_stop_time_and_fade(value pSound)
	{
		ma_sound_reset_stop_time_and_fade((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_volume(value pSound, double volume)
	{
		ma_sound_set_volume((ma_sound *)val_data(pSound), volume);
	}

	double lime_ma_sound_get_volume(value pSound)
	{
		return ma_sound_get_volume((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_pan(value pSound, double pan)
	{
		ma_sound_set_pan((ma_sound *)val_data(pSound), pan);
	}

	double lime_ma_sound_get_pan(value pSound)
	{
		return ma_sound_get_pan((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_pan_mode(value pSound, int panMode)
	{
		ma_sound_set_pan_mode((ma_sound *)val_data(pSound), (ma_pan_mode)panMode);
	}

	int lime_ma_sound_get_pan_mode(value pSound)
	{
		return ma_sound_get_pan_mode((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_pitch(value pSound, double pitch)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		ma_sound_set_pitch(sound, pitch);

		ma_sound_notifications_data *data = ma_sound_get_state(sound);

		if (data)
		{
			data->anchored = false;
		}
	}

	double lime_ma_sound_get_pitch(value pSound)
	{
		return ma_sound_get_pitch((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_spatialization_enabled(value pSound, bool enabled)
	{
		ma_sound_set_spatialization_enabled((ma_sound *)val_data(pSound), enabled);
	}

	bool lime_ma_sound_is_spatialization_enabled(value pSound)
	{
		return ma_sound_is_spatialization_enabled((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_pinned_listener_index(value pSound, int listenerIndex)
	{
		ma_sound_set_pinned_listener_index((ma_sound *)val_data(pSound), listenerIndex);
	}

	int lime_ma_sound_get_pinned_listener_index(value pSound)
	{
		return ma_sound_get_pinned_listener_index((ma_sound *)val_data(pSound));
	}

	int lime_ma_sound_get_listener_index(value pSound)
	{
		return ma_sound_get_listener_index((ma_sound *)val_data(pSound));
	}

	value lime_ma_sound_get_direction_to_listener(value pSound)
	{
		return alloc_ma_vec3f(ma_sound_get_direction_to_listener((ma_sound *)val_data(pSound)));
	}

	void lime_ma_sound_set_position(value pSound, double x, double y, double z)
	{
		ma_sound_set_position((ma_sound *)val_data(pSound), x, y, z);
	}

	value lime_ma_sound_get_position(value pSound)
	{
		return alloc_ma_vec3f(ma_sound_get_position((ma_sound *)val_data(pSound)));
	}

	void lime_ma_sound_set_direction(value pSound, double x, double y, double z)
	{
		ma_sound_set_direction((ma_sound *)val_data(pSound), x, y, z);
	}

	value lime_ma_sound_get_direction(value pSound)
	{
		return alloc_ma_vec3f(ma_sound_get_direction((ma_sound *)val_data(pSound)));
	}

	void lime_ma_sound_set_velocity(value pSound, double x, double y, double z)
	{
		ma_sound_set_velocity((ma_sound *)val_data(pSound), x, y, z);
	}

	value lime_ma_sound_get_velocity(value pSound)
	{
		return alloc_ma_vec3f(ma_sound_get_velocity((ma_sound *)val_data(pSound)));
	}

	void lime_ma_sound_set_attenuation_model(value pSound, int attenuationModel)
	{
		ma_attenuation_model attenuation_model = ma_attenuation_model_none;

		switch (attenuationModel)
		{
			case 1:
				attenuation_model = ma_attenuation_model_inverse;
				break;
			case 2:
				attenuation_model = ma_attenuation_model_linear;
				break;
			case 3:
				attenuation_model = ma_attenuation_model_exponential;
				break;
		}

		ma_sound_set_attenuation_model((ma_sound *)val_data(pSound), attenuation_model, NULL);
	}

	int lime_ma_sound_get_attenuation_model(value pSound)
	{
		ma_attenuation_model attenuation_model = ma_sound_get_attenuation_model((ma_sound *)val_data(pSound));

		if (attenuation_model == ma_attenuation_model_inverse)
		{
			return 1;
		}
		else if (attenuation_model == ma_attenuation_model_linear)
		{
			return 2;
		}
		else if (attenuation_model == ma_attenuation_model_exponential)
		{
			return 3;
		}

		return 0;
	}

	void lime_ma_sound_set_positioning(value pSound, int positioning)
	{
		ma_sound_set_positioning((ma_sound *)val_data(pSound), (ma_positioning)positioning);
	}

	int lime_ma_sound_get_positioning(value pSound)
	{
		return ma_sound_get_positioning((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_rolloff(value pSound, double rolloff)
	{
		ma_sound_set_rolloff((ma_sound *)val_data(pSound), rolloff);
	}

	double lime_ma_sound_get_rolloff(value pSound)
	{
		return ma_sound_get_rolloff((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_min_gain(value pSound, double minGain)
	{
		ma_sound_set_min_gain((ma_sound *)val_data(pSound), minGain);
	}

	double lime_ma_sound_get_min_gain(value pSound)
	{
		return ma_sound_get_min_gain((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_max_gain(value pSound, double maxGain)
	{
		ma_sound_set_max_gain((ma_sound *)val_data(pSound), maxGain);
	}

	double lime_ma_sound_get_max_gain(value pSound)
	{
		return ma_sound_get_max_gain((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_min_distance(value pSound, double minDistance)
	{
		ma_sound_set_min_distance((ma_sound *)val_data(pSound), minDistance);
	}

	double lime_ma_sound_get_min_distance(value pSound)
	{
		return ma_sound_get_min_distance((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_max_distance(value pSound, double maxDistance)
	{
		ma_sound_set_max_distance((ma_sound *)val_data(pSound), maxDistance);
	}

	double lime_ma_sound_get_max_distance(value pSound)
	{
		return ma_sound_get_max_distance((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_cone(value pSound, double innerAngleInRadians, double outerAngleInRadians, double outerGain)
	{
		ma_sound_set_cone((ma_sound *)val_data(pSound), innerAngleInRadians, outerAngleInRadians, outerGain);
	}

	value lime_ma_sound_get_cone(value pSound)
	{
		ma_vec3f result;

		ma_sound_get_cone((ma_sound *)val_data(pSound), &(result.x), &(result.y), &(result.z));

		return alloc_ma_vec3f(result);
	}

	void lime_ma_sound_set_doppler_factor(value pSound, double dopplerFactor)
	{
		ma_sound_set_doppler_factor((ma_sound *)val_data(pSound), dopplerFactor);
	}

	double lime_ma_sound_get_doppler_factor(value pSound)
	{
		return ma_sound_get_doppler_factor((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_directional_attenuation_factor(value pSound, double directionalAttenuationFactor)
	{
		ma_sound_set_directional_attenuation_factor((ma_sound *)val_data(pSound), directionalAttenuationFactor);
	}

	double lime_ma_sound_get_directional_attenuation_factor(value pSound)
	{
		return ma_sound_get_directional_attenuation_factor((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_fade_in_pcm_frames(value pSound, double volumeBeg, double volumeEnd, value fadeLengthInFrames)
	{
		ma_sound_set_fade_in_pcm_frames((ma_sound *)val_data(pSound), volumeBeg, volumeEnd, (ma_uint64)val_int64(fadeLengthInFrames));
	}

	void lime_ma_sound_set_fade_in_milliseconds(value pSound, double volumeBeg, double volumeEnd, value fadeLengthInMilliseconds)
	{
		ma_sound_set_fade_in_milliseconds((ma_sound *)val_data(pSound), volumeBeg, volumeEnd, (ma_uint64)val_int64(fadeLengthInMilliseconds));
	}

	void lime_ma_sound_set_fade_start_in_pcm_frames(value pSound, double volumeBeg, double volumeEnd, value fadeLengthInFrames, value absoluteGlobalTimeInFrames)
	{
		ma_sound_set_fade_start_in_pcm_frames((ma_sound *)val_data(pSound), volumeBeg, volumeEnd, (ma_uint64)val_int64(fadeLengthInFrames), (ma_uint64)val_int64(absoluteGlobalTimeInFrames));
	}

	void lime_ma_sound_set_fade_start_in_milliseconds(value pSound, double volumeBeg, double volumeEnd, value fadeLengthInMilliseconds, value absoluteGlobalTimeInMilliseconds)
	{
		ma_sound_set_fade_start_in_milliseconds((ma_sound *)val_data(pSound), volumeBeg, volumeEnd, (ma_uint64)val_int64(fadeLengthInMilliseconds), (ma_uint64)val_int64(absoluteGlobalTimeInMilliseconds));
	}

	double lime_ma_sound_get_current_fade_volume(value pSound)
	{
		return ma_sound_get_current_fade_volume((ma_sound *)val_data(pSound));
	}

	void lime_ma_sound_set_start_time_in_pcm_frames(value pSound, value absoluteGlobalTimeInFrames)
	{
		ma_sound_set_start_time_in_pcm_frames((ma_sound *)val_data(pSound), (ma_uint64)val_int64(absoluteGlobalTimeInFrames));
	}

	void lime_ma_sound_set_start_time_in_milliseconds(value pSound, value absoluteGlobalTimeInMilliseconds)
	{
		ma_sound_set_start_time_in_milliseconds((ma_sound *)val_data(pSound), (ma_uint64)val_int64(absoluteGlobalTimeInMilliseconds));
	}

	void lime_ma_sound_set_stop_time_in_pcm_frames(value pSound, value absoluteGlobalTimeInFrames)
	{
		ma_sound_set_stop_time_in_pcm_frames((ma_sound *)val_data(pSound), (ma_uint64)val_int64(absoluteGlobalTimeInFrames));
	}

	void lime_ma_sound_set_stop_time_in_milliseconds(value pSound, value absoluteGlobalTimeInMilliseconds)
	{
		ma_sound_set_stop_time_in_milliseconds((ma_sound *)val_data(pSound), (ma_uint64)val_int64(absoluteGlobalTimeInMilliseconds));
	}

	void lime_ma_sound_set_stop_time_with_fade_in_pcm_frames(value pSound, value stopAbsoluteGlobalTimeInFrames, value fadeLengthInFrames)
	{
		ma_sound_set_stop_time_with_fade_in_pcm_frames((ma_sound *)val_data(pSound), (ma_uint64)val_int64(stopAbsoluteGlobalTimeInFrames), (ma_uint64)val_int64(fadeLengthInFrames));
	}

	void lime_ma_sound_set_stop_time_with_fade_in_milliseconds(value pSound, value stopAbsoluteGlobalTimeInMilliseconds, value fadeLengthInMilliseconds)
	{
		ma_sound_set_stop_time_with_fade_in_milliseconds((ma_sound *)val_data(pSound), (ma_uint64)val_int64(stopAbsoluteGlobalTimeInMilliseconds), (ma_uint64)val_int64(fadeLengthInMilliseconds));
	}

	bool lime_ma_sound_is_playing(value pSound)
	{
		return ma_sound_is_playing((ma_sound *)val_data(pSound));
	}

	value lime_ma_sound_get_time_in_pcm_frames(value pSound)
	{
		return alloc_int64(ma_sound_get_time_in_pcm_frames((ma_sound *)val_data(pSound)));
	}

	value lime_ma_sound_get_time_in_milliseconds(value pSound)
	{
		return alloc_int64(ma_sound_get_time_in_milliseconds((ma_sound *)val_data(pSound)));
	}

	void lime_ma_sound_set_looping(value pSound, bool isLooping)
	{
		ma_sound_set_looping((ma_sound *)val_data(pSound), isLooping);
	}

	bool lime_ma_sound_is_looping(value pSound)
	{
		return ma_sound_is_looping((ma_sound *)val_data(pSound));
	}

	bool lime_ma_sound_at_end(value pSound)
	{
		return ma_sound_at_end((ma_sound *)val_data(pSound));
	}

	static ma_result ma_sound_jump(ma_sound *sound, ma_sound_notifications_data *data, ma_uint64 frame)
	{
		if (!data)
		{
			return ma_sound_seek_to_pcm_frame(sound, frame);
		}

		std::lock_guard<std::mutex> guard(static_cast<ma_engine_state *>(ma_sound_get_engine(sound))->mixing);

		data->joining = true;

		return ma_sound_seek_to_pcm_frame(sound, frame);
	}

	int lime_ma_sound_seek_to_pcm_frame(value pSound, value frameIndex)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);

		const ma_result result = ma_sound_jump(sound, ma_sound_get_state(sound), (ma_uint64)val_int64(frameIndex));

		ma_sound_reset_clock(sound);

		return result;
	}

	int lime_ma_sound_seek_to_second(value pSound, double seekPointInSeconds)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);
		ma_sound_notifications_data *data = ma_sound_get_state(sound);

		const ma_uint32 sampleRate = data ? ma_sound_get_source_rate(sound, data) : 0;

		if (sampleRate == 0)
		{
			return ma_sound_seek_to_second(sound, seekPointInSeconds);
		}

		const ma_result result = ma_sound_jump(sound, data, (ma_uint64)((std::max)(seekPointInSeconds, 0.0) * sampleRate + 0.5));

		ma_sound_reset_clock(sound);

		return result;
	}

	value lime_ma_sound_get_data_format(value pSound)
	{
		ma_format format;
		ma_uint32 channels;
		ma_uint32 sampleRate;
		ma_channel channelMap[MA_MAX_CHANNELS];

		if (ma_sound_get_data_format((ma_sound *)val_data(pSound), &format, &channels, &sampleRate, channelMap, MA_MAX_CHANNELS) != MA_SUCCESS)
		{
			return alloc_null();
		}

		value data_format = alloc_empty_object();

		alloc_field(data_format, val_id("format"), alloc_int(format));
		alloc_field(data_format, val_id("channels"), alloc_int(channels));
		alloc_field(data_format, val_id("sampleRate"), alloc_int(sampleRate));

		value jChannelMap = alloc_array(channels);

		for (ma_uint32 i = 0; i < channels; i++)
		{
			val_array_set_i(jChannelMap, i, alloc_int(channelMap[i]));
		}

		alloc_field(data_format, val_id("channelMap"), jChannelMap);

		return data_format;
	}

	value lime_ma_sound_get_cursor_in_pcm_frames(value pSound)
	{
		ma_uint64 cursor = 0;

		ma_sound_get_cursor_in_pcm_frames((ma_sound *)val_data(pSound), &cursor);

		return alloc_int64(cursor);
	}

	value lime_ma_sound_get_length_in_pcm_frames(value pSound)
	{
		ma_uint64 length = 0;

		ma_sound_get_length_in_pcm_frames((ma_sound *)val_data(pSound), &length);

		return alloc_int64(length);
	}

	double lime_ma_sound_get_cursor_in_seconds(value pSound)
	{
		ma_sound *sound = (ma_sound *)val_data(pSound);
		ma_sound_notifications_data *data = ma_sound_get_state(sound);

		if (data && ma_sound_get_source_rate(sound, data) > 0)
		{
			return ma_sound_get_exact_cursor(sound, data);
		}

		float cursor = 0.0f;

		ma_sound_get_cursor_in_seconds((ma_sound *)val_data(pSound), &cursor);

		return cursor;
	}

	double lime_ma_sound_get_length_in_seconds(value pSound)
	{
		float length = 0.0f;

		ma_sound_get_length_in_seconds((ma_sound *)val_data(pSound), &length);

		return length;
	}

	value lime_ma_get_format_name(int format)
	{
		return alloc_string(ma_get_format_name((ma_format)format));
	}

	int lime_ma_get_bytes_per_sample(int format)
	{
		return ma_get_bytes_per_sample((ma_format)format);
	}

	int lime_ma_get_bytes_per_frame(int format, int channels)
	{
		return ma_get_bytes_per_frame((ma_format)format, channels);
	}

	value lime_ma_log_level_to_string(int logLevel)
	{
		return alloc_string(ma_log_level_to_string(logLevel));
	}

	DEFINE_PRIME0(lime_ma_log_init);
	DEFINE_PRIME1v(lime_ma_log_uninit);
	DEFINE_PRIME2(lime_ma_log_register_callback);
	DEFINE_PRIME2(lime_ma_log_unregister_callback);
	DEFINE_PRIME3(lime_ma_log_post);
	DEFINE_PRIME2(lime_ma_decoder_init_file);
	DEFINE_PRIME2(lime_ma_decoder_init_memory);
	DEFINE_PRIME1v(lime_ma_decoder_uninit);
	DEFINE_PRIME3(lime_ma_decoder_read_pcm_frames);
	DEFINE_PRIME2(lime_ma_decoder_seek_to_pcm_frame);
	DEFINE_PRIME1(lime_ma_decoder_get_data_format);
	DEFINE_PRIME1(lime_ma_decoder_get_cursor_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_decoder_get_length_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_decoder_get_available_frames);
	DEFINE_PRIME1(lime_ma_audio_buffer_init);
	DEFINE_PRIME1(lime_ma_audio_buffer_init_and_copy_data);
	DEFINE_PRIME1v(lime_ma_audio_buffer_uninit);
	DEFINE_PRIME3(lime_ma_audio_buffer_read_pcm_frames);
	DEFINE_PRIME2(lime_ma_audio_buffer_seek_to_pcm_frame);
	DEFINE_PRIME3(lime_ma_audio_buffer_map);
	DEFINE_PRIME2(lime_ma_audio_buffer_unmap);
	DEFINE_PRIME1(lime_ma_audio_buffer_at_end);
	DEFINE_PRIME1(lime_ma_audio_buffer_get_cursor_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_audio_buffer_get_length_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_audio_buffer_get_available_frames);
	DEFINE_PRIME1(lime_ma_audio_ring_buffer_init);
	DEFINE_PRIME1v(lime_ma_audio_ring_buffer_uninit);
	DEFINE_PRIME3(lime_ma_audio_ring_buffer_map_produce);
	DEFINE_PRIME2v(lime_ma_audio_ring_buffer_unmap_produce);
	DEFINE_PRIME3(lime_ma_audio_ring_buffer_map_consume);
	DEFINE_PRIME2v(lime_ma_audio_ring_buffer_unmap_consume);
	DEFINE_PRIME3(lime_ma_audio_ring_buffer_write_pcm_frames);
	DEFINE_PRIME3(lime_ma_audio_ring_buffer_read_pcm_frames);
	DEFINE_PRIME1(lime_ma_audio_ring_buffer_get_length_in_pcm_frames);
	DEFINE_PRIME4(lime_ma_node_attach_output_bus);
	DEFINE_PRIME2(lime_ma_node_detach_output_bus);
	DEFINE_PRIME1(lime_ma_node_detach_all_output_buses);
	DEFINE_PRIME2(lime_ma_biquad_node_init);
	DEFINE_PRIME2(lime_ma_biquad_node_reinit);
	DEFINE_PRIME1v(lime_ma_biquad_node_uninit);
	DEFINE_PRIME2(lime_ma_lpf_node_init);
	DEFINE_PRIME2(lime_ma_lpf_node_reinit);
	DEFINE_PRIME1v(lime_ma_lpf_node_uninit);
	DEFINE_PRIME2(lime_ma_hpf_node_init);
	DEFINE_PRIME2(lime_ma_hpf_node_reinit);
	DEFINE_PRIME1v(lime_ma_hpf_node_uninit);
	DEFINE_PRIME2(lime_ma_bpf_node_init);
	DEFINE_PRIME2(lime_ma_bpf_node_reinit);
	DEFINE_PRIME1v(lime_ma_bpf_node_uninit);
	DEFINE_PRIME2(lime_ma_notch_node_init);
	DEFINE_PRIME2(lime_ma_notch_node_reinit);
	DEFINE_PRIME1v(lime_ma_notch_node_uninit);
	DEFINE_PRIME2(lime_ma_peak_node_init);
	DEFINE_PRIME2(lime_ma_peak_node_reinit);
	DEFINE_PRIME1v(lime_ma_peak_node_uninit);
	DEFINE_PRIME2(lime_ma_loshelf_node_init);
	DEFINE_PRIME2(lime_ma_loshelf_node_reinit);
	DEFINE_PRIME1v(lime_ma_loshelf_node_uninit);
	DEFINE_PRIME2(lime_ma_hishelf_node_init);
	DEFINE_PRIME2(lime_ma_hishelf_node_reinit);
	DEFINE_PRIME1v(lime_ma_hishelf_node_uninit);
	DEFINE_PRIME2(lime_ma_delay_node_init);
	DEFINE_PRIME1v(lime_ma_delay_node_uninit);
	DEFINE_PRIME2v(lime_ma_delay_node_set_decay);
	DEFINE_PRIME1(lime_ma_delay_node_get_decay);
	DEFINE_PRIME2(lime_ma_bridge_node_init);
	DEFINE_PRIME1v(lime_ma_bridge_node_uninit);
	DEFINE_PRIME1(lime_ma_bridge_node_get_input_ring_buffer);
	DEFINE_PRIME1(lime_ma_bridge_node_get_output_ring_buffer);
	DEFINE_PRIME2(lime_ma_reverb_node_init);
	DEFINE_PRIME1v(lime_ma_reverb_node_uninit);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_room_size);
	DEFINE_PRIME1(lime_ma_reverb_node_get_room_size);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_damping);
	DEFINE_PRIME1(lime_ma_reverb_node_get_damping);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_width);
	DEFINE_PRIME1(lime_ma_reverb_node_get_width);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_wet);
	DEFINE_PRIME1(lime_ma_reverb_node_get_wet);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_dry);
	DEFINE_PRIME1(lime_ma_reverb_node_get_dry);
	DEFINE_PRIME2v(lime_ma_reverb_node_set_mode);
	DEFINE_PRIME1(lime_ma_reverb_node_get_mode);
	DEFINE_PRIME1(lime_ma_engine_init);
	DEFINE_PRIME1v(lime_ma_engine_uninit);
	DEFINE_PRIME3(lime_ma_engine_read_pcm_frames);
	DEFINE_PRIME1(lime_ma_engine_get_node_graph);
	DEFINE_PRIME1(lime_ma_engine_get_log);
	DEFINE_PRIME1(lime_ma_engine_get_endpoint);
	DEFINE_PRIME1(lime_ma_engine_get_time_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_engine_get_time_in_milliseconds);
	DEFINE_PRIME2(lime_ma_engine_set_time_in_pcm_frames);
	DEFINE_PRIME2(lime_ma_engine_set_time_in_milliseconds);
	DEFINE_PRIME1(lime_ma_engine_get_channels);
	DEFINE_PRIME1(lime_ma_engine_get_sample_rate);
	DEFINE_PRIME1(lime_ma_engine_get_latency);
	DEFINE_PRIME5v(lime_ma_engine_apply_together);
	DEFINE_PRIME1(lime_ma_engine_start);
	DEFINE_PRIME1(lime_ma_engine_stop);
	DEFINE_PRIME1(lime_ma_engine_get_glitches);
	DEFINE_PRIME2(lime_ma_engine_set_period);
	DEFINE_PRIME3v(lime_ma_engine_set_limiter);
	DEFINE_PRIME1(lime_ma_engine_get_limiter_gain);
	DEFINE_PRIME1(lime_ma_engine_get_output_peak);
	DEFINE_PRIME2(lime_ma_engine_set_volume);
	DEFINE_PRIME1(lime_ma_engine_get_volume);
	DEFINE_PRIME2(lime_ma_engine_set_gain_db);
	DEFINE_PRIME1(lime_ma_engine_get_gain_db);
	DEFINE_PRIME1(lime_ma_engine_get_listener_count);
	DEFINE_PRIME4(lime_ma_engine_find_closest_listener);
	DEFINE_PRIME5v(lime_ma_engine_listener_set_position);
	DEFINE_PRIME2(lime_ma_engine_listener_get_position);
	DEFINE_PRIME5v(lime_ma_engine_listener_set_direction);
	DEFINE_PRIME2(lime_ma_engine_listener_get_direction);
	DEFINE_PRIME5v(lime_ma_engine_listener_set_velocity);
	DEFINE_PRIME2(lime_ma_engine_listener_get_velocity);
	DEFINE_PRIME5v(lime_ma_engine_listener_set_cone);
	DEFINE_PRIME2(lime_ma_engine_listener_get_cone);
	DEFINE_PRIME5v(lime_ma_engine_listener_set_world_up);
	DEFINE_PRIME2(lime_ma_engine_listener_get_world_up);
	DEFINE_PRIME3v(lime_ma_engine_listener_set_enabled);
	DEFINE_PRIME2(lime_ma_engine_listener_is_enabled);
	DEFINE_PRIME2(lime_ma_sound_init);
	DEFINE_PRIME1v(lime_ma_sound_uninit);
	DEFINE_PRIME3(lime_ma_sound_add_tap);
	DEFINE_PRIME3v(lime_ma_sound_remove_tap);
	DEFINE_PRIME1(lime_ma_sound_get_engine);
	DEFINE_PRIME1(lime_ma_sound_get_data_source);
	DEFINE_PRIME1(lime_ma_sound_start);
	DEFINE_PRIME1(lime_ma_sound_stop);
	DEFINE_PRIME2(lime_ma_sound_stop_with_fade_in_pcm_frames);
	DEFINE_PRIME2(lime_ma_sound_stop_with_fade_in_milliseconds);
	DEFINE_PRIME1v(lime_ma_sound_reset_start_time);
	DEFINE_PRIME1v(lime_ma_sound_reset_stop_time);
	DEFINE_PRIME1v(lime_ma_sound_reset_fade);
	DEFINE_PRIME1v(lime_ma_sound_reset_stop_time_and_fade);
	DEFINE_PRIME2v(lime_ma_sound_set_volume);
	DEFINE_PRIME1(lime_ma_sound_get_volume);
	DEFINE_PRIME2v(lime_ma_sound_set_pan);
	DEFINE_PRIME1(lime_ma_sound_get_pan);
	DEFINE_PRIME2v(lime_ma_sound_set_pan_mode);
	DEFINE_PRIME1(lime_ma_sound_get_pan_mode);
	DEFINE_PRIME2v(lime_ma_sound_set_pitch);
	DEFINE_PRIME1(lime_ma_sound_get_pitch);
	DEFINE_PRIME2v(lime_ma_sound_set_spatialization_enabled);
	DEFINE_PRIME1(lime_ma_sound_is_spatialization_enabled);
	DEFINE_PRIME2v(lime_ma_sound_set_pinned_listener_index);
	DEFINE_PRIME1(lime_ma_sound_get_pinned_listener_index);
	DEFINE_PRIME1(lime_ma_sound_get_listener_index);
	DEFINE_PRIME1(lime_ma_sound_get_direction_to_listener);
	DEFINE_PRIME4v(lime_ma_sound_set_position);
	DEFINE_PRIME1(lime_ma_sound_get_position);
	DEFINE_PRIME4v(lime_ma_sound_set_direction);
	DEFINE_PRIME1(lime_ma_sound_get_direction);
	DEFINE_PRIME4v(lime_ma_sound_set_velocity);
	DEFINE_PRIME1(lime_ma_sound_get_velocity);
	DEFINE_PRIME2v(lime_ma_sound_set_attenuation_model);
	DEFINE_PRIME1(lime_ma_sound_get_attenuation_model);
	DEFINE_PRIME2v(lime_ma_sound_set_positioning);
	DEFINE_PRIME1(lime_ma_sound_get_positioning);
	DEFINE_PRIME2v(lime_ma_sound_set_rolloff);
	DEFINE_PRIME1(lime_ma_sound_get_rolloff);
	DEFINE_PRIME2v(lime_ma_sound_set_min_gain);
	DEFINE_PRIME1(lime_ma_sound_get_min_gain);
	DEFINE_PRIME2v(lime_ma_sound_set_max_gain);
	DEFINE_PRIME1(lime_ma_sound_get_max_gain);
	DEFINE_PRIME2v(lime_ma_sound_set_min_distance);
	DEFINE_PRIME1(lime_ma_sound_get_min_distance);
	DEFINE_PRIME2v(lime_ma_sound_set_max_distance);
	DEFINE_PRIME1(lime_ma_sound_get_max_distance);
	DEFINE_PRIME4v(lime_ma_sound_set_cone);
	DEFINE_PRIME1(lime_ma_sound_get_cone);
	DEFINE_PRIME2v(lime_ma_sound_set_doppler_factor);
	DEFINE_PRIME1(lime_ma_sound_get_doppler_factor);
	DEFINE_PRIME2v(lime_ma_sound_set_directional_attenuation_factor);
	DEFINE_PRIME1(lime_ma_sound_get_directional_attenuation_factor);
	DEFINE_PRIME4v(lime_ma_sound_set_fade_in_pcm_frames);
	DEFINE_PRIME4v(lime_ma_sound_set_fade_in_milliseconds);
	DEFINE_PRIME5v(lime_ma_sound_set_fade_start_in_pcm_frames);
	DEFINE_PRIME5v(lime_ma_sound_set_fade_start_in_milliseconds);
	DEFINE_PRIME1(lime_ma_sound_get_current_fade_volume);
	DEFINE_PRIME2v(lime_ma_sound_set_start_time_in_pcm_frames);
	DEFINE_PRIME2v(lime_ma_sound_set_start_time_in_milliseconds);
	DEFINE_PRIME2v(lime_ma_sound_set_stop_time_in_pcm_frames);
	DEFINE_PRIME2v(lime_ma_sound_set_stop_time_in_milliseconds);
	DEFINE_PRIME3v(lime_ma_sound_set_stop_time_with_fade_in_pcm_frames);
	DEFINE_PRIME3v(lime_ma_sound_set_stop_time_with_fade_in_milliseconds);
	DEFINE_PRIME1(lime_ma_sound_is_playing);
	DEFINE_PRIME1(lime_ma_sound_get_time_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_sound_get_time_in_milliseconds);
	DEFINE_PRIME2v(lime_ma_sound_set_looping);
	DEFINE_PRIME1(lime_ma_sound_is_looping);
	DEFINE_PRIME1(lime_ma_sound_at_end);
	DEFINE_PRIME2(lime_ma_sound_seek_to_pcm_frame);
	DEFINE_PRIME2(lime_ma_sound_seek_to_second);
	DEFINE_PRIME1(lime_ma_sound_get_data_format);
	DEFINE_PRIME1(lime_ma_sound_get_cursor_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_sound_get_length_in_pcm_frames);
	DEFINE_PRIME1(lime_ma_sound_get_cursor_in_seconds);
	DEFINE_PRIME1(lime_ma_sound_get_smooth_cursor_in_seconds);
	DEFINE_PRIME1(lime_ma_sound_get_length_in_seconds);
	DEFINE_PRIME1(lime_ma_get_format_name);
	DEFINE_PRIME1(lime_ma_get_bytes_per_sample);
	DEFINE_PRIME2(lime_ma_get_bytes_per_frame);
	DEFINE_PRIME1(lime_ma_log_level_to_string);

} // namespace lime

extern "C" int lime_ma_register_prims()
{
	return 0;
}
