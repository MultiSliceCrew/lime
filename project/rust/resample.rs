use core::sync::atomic::{AtomicPtr, Ordering};

const TAPS: usize = 24;
const PHASES: usize = 256;
const CHUNK: usize = 512;
const PI: f64 = core::f64::consts::PI;
const RATIOS: [f64; 7] = [1.0, 1.0885, 1.25, 1.5, 2.0, 3.0, 4.36];
const LONGEST: usize = half_of(RATIOS[RATIOS.len() - 1]);

extern "C" {
    fn sin(value: f64) -> f64;
    fn sqrt(value: f64) -> f64;
    fn calloc(count: usize, size: usize) -> *mut u8;
    fn free(memory: *mut u8);
}

const fn half_of(ratio: f64) -> usize {
    let taps = TAPS as f64 * ratio;
    let whole = taps as usize;
    let taps = if whole as f64 == taps { whole } else { whole + 1 };
    taps.div_ceil(4) * 4
}

struct Table {
    half: usize,
    taps: usize,
    values: *mut f32,
}

static TABLES: [AtomicPtr<Table>; RATIOS.len()] = [const { AtomicPtr::new(core::ptr::null_mut()) }; RATIOS.len()];

fn bessel(value: f64) -> f64 {
    let mut sum = 1.0;
    let mut term = 1.0;
    for i in 1..60 {
        term *= value * 0.5 / i as f64;
        let square = term * term;
        sum += square;
        if square < sum * 1e-14 {
            break;
        }
    }
    sum
}

unsafe fn build(index: usize) -> *mut Table {
    let ratio = RATIOS[index];
    let half = half_of(ratio);
    let taps = half * 2;
    let table = calloc(1, core::mem::size_of::<Table>()) as *mut Table;
    let values = calloc(taps * (PHASES + 1), core::mem::size_of::<f32>()) as *mut f32;
    if table.is_null() || values.is_null() {
        free(table as *mut u8);
        free(values as *mut u8);
        return core::ptr::null_mut();
    }
    let beta = 9.0;
    let scale = bessel(beta);
    let cutoff = 0.962 / ratio;
    let mut row = [0f64; LONGEST * 2];
    for phase in 0..=PHASES {
        let fraction = phase as f64 / PHASES as f64;
        let mut sum = 0.0;
        for (i, value) in row[..taps].iter_mut().enumerate() {
            let x = i as f64 - (half - 1) as f64 - fraction;
            let place = x / half as f64;
            let window = if place <= -1.0 || place >= 1.0 {
                0.0
            } else {
                bessel(beta * sqrt(1.0 - place * place)) / scale
            };
            let angle = PI * cutoff * x;
            let wave = if angle > -1e-9 && angle < 1e-9 { 1.0 } else { sin(angle) / angle };
            *value = wave * window;
            sum += *value;
        }
        for (i, value) in row[..taps].iter().enumerate() {
            *values.add(phase * taps + i) = (*value / sum) as f32;
        }
    }
    table.write(Table { half, taps, values });
    table
}

unsafe fn table(index: usize) -> *const Table {
    let place = &TABLES[index];
    let found = place.load(Ordering::Acquire);
    if !found.is_null() {
        return found;
    }
    let made = build(index);
    if made.is_null() {
        return made;
    }
    match place.compare_exchange(core::ptr::null_mut(), made, Ordering::AcqRel, Ordering::Acquire) {
        Ok(_) => made,
        Err(other) => {
            free((*made).values as *mut u8);
            free(made as *mut u8);
            other
        }
    }
}

fn table_for(rate_in: u32, rate_out: u32) -> usize {
    let ratio = rate_in as f64 / rate_out as f64;
    RATIOS.iter().position(|limit| ratio <= *limit + 0.001).unwrap_or(RATIOS.len() - 1)
}

#[repr(C)]
struct Resampler {
    table: *const Table,
    channels: usize,
    rate_in: u32,
    rate_out: u32,
    step: usize,
    step_fraction: u32,
    fraction: u32,
    position: usize,
    frames: usize,
    history: *mut f32,
}

const CAPACITY: usize = LONGEST * 2 + CHUNK;
const HEADER: usize = (core::mem::size_of::<Resampler>() + 63) & !63;

fn common(mut a: u32, mut b: u32) -> u32 {
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a
}

type Stereo = unsafe fn(*const f32, *const f32, *const f32, usize, f32) -> [f32; 2];

#[cfg(target_arch = "x86")]
use core::arch::x86::*;
#[cfg(target_arch = "x86_64")]
use core::arch::x86_64::*;

#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
#[target_feature(enable = "avx2,fma")]
unsafe fn stereo_wide(low: *const f32, high: *const f32, input: *const f32, taps: usize, mix: f32) -> [f32; 2] {
    let mixes = _mm256_set1_ps(mix);
    let mut first = _mm256_setzero_ps();
    let mut second = _mm256_setzero_ps();
    let mut i = 0;
    while i < taps {
        let start = _mm256_loadu_ps(low.add(i));
        let kernel = _mm256_fmadd_ps(_mm256_sub_ps(_mm256_loadu_ps(high.add(i)), start), mixes, start);
        let kernel = _mm256_castpd_ps(_mm256_permute4x64_pd(_mm256_castps_pd(kernel), 0b11_01_10_00));
        first = _mm256_fmadd_ps(_mm256_unpacklo_ps(kernel, kernel), _mm256_loadu_ps(input.add(i * 2)), first);
        second = _mm256_fmadd_ps(_mm256_unpackhi_ps(kernel, kernel), _mm256_loadu_ps(input.add(i * 2 + 8)), second);
        i += 8;
    }
    let sum = _mm256_add_ps(first, second);
    pairs(_mm_add_ps(_mm256_castps256_ps128(sum), _mm256_extractf128_ps(sum, 1)))
}

#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
#[target_feature(enable = "sse2")]
unsafe fn pairs(sum: __m128) -> [f32; 2] {
    let sum = _mm_add_ps(sum, _mm_movehl_ps(sum, sum));
    [_mm_cvtss_f32(sum), _mm_cvtss_f32(_mm_shuffle_ps(sum, sum, 1))]
}

#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
#[target_feature(enable = "sse2")]
unsafe fn stereo_plain(low: *const f32, high: *const f32, input: *const f32, taps: usize, mix: f32) -> [f32; 2] {
    let mixes = _mm_set1_ps(mix);
    let mut first = _mm_setzero_ps();
    let mut second = _mm_setzero_ps();
    let mut i = 0;
    while i < taps {
        let start = _mm_loadu_ps(low.add(i));
        let kernel = _mm_add_ps(start, _mm_mul_ps(_mm_sub_ps(_mm_loadu_ps(high.add(i)), start), mixes));
        first = _mm_add_ps(first, _mm_mul_ps(_mm_unpacklo_ps(kernel, kernel), _mm_loadu_ps(input.add(i * 2))));
        second = _mm_add_ps(second, _mm_mul_ps(_mm_unpackhi_ps(kernel, kernel), _mm_loadu_ps(input.add(i * 2 + 4))));
        i += 4;
    }
    pairs(_mm_add_ps(first, second))
}

#[cfg(target_arch = "aarch64")]
unsafe fn stereo_plain(low: *const f32, high: *const f32, input: *const f32, taps: usize, mix: f32) -> [f32; 2] {
    use core::arch::aarch64::*;
    let mut left = vdupq_n_f32(0.0);
    let mut right = vdupq_n_f32(0.0);
    let mut i = 0;
    while i < taps {
        let start = vld1q_f32(low.add(i));
        let kernel = vfmaq_n_f32(start, vsubq_f32(vld1q_f32(high.add(i)), start), mix);
        let values = vld2q_f32(input.add(i * 2));
        left = vfmaq_f32(left, kernel, values.0);
        right = vfmaq_f32(right, kernel, values.1);
        i += 4;
    }
    [vaddvq_f32(left), vaddvq_f32(right)]
}

#[cfg(not(any(target_arch = "x86", target_arch = "x86_64", target_arch = "aarch64")))]
unsafe fn stereo_plain(low: *const f32, high: *const f32, input: *const f32, taps: usize, mix: f32) -> [f32; 2] {
    let mut lefts = [0f32; 4];
    let mut rights = [0f32; 4];
    for block in 0..taps / 4 {
        let low = &*(low.add(block * 4) as *const [f32; 4]);
        let high = &*(high.add(block * 4) as *const [f32; 4]);
        let values = &*(input.add(block * 8) as *const [f32; 8]);
        for i in 0..4 {
            let kernel = low[i] + (high[i] - low[i]) * mix;
            lefts[i] += kernel * values[i * 2];
            rights[i] += kernel * values[i * 2 + 1];
        }
    }
    [(lefts[0] + lefts[2]) + (lefts[1] + lefts[3]), (rights[0] + rights[2]) + (rights[1] + rights[3])]
}

fn stereo() -> Stereo {
    #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
    if crate::cpu::wide() {
        return stereo_wide;
    }
    stereo_plain
}

unsafe fn any_channels(output: *mut f32, low: *const f32, high: *const f32, input: *const f32, channels: usize, taps: usize, mix: f32) {
    for channel in 0..channels {
        let mut sums = [0f32; 4];
        for i in 0..taps {
            let start = *low.add(i);
            sums[i % 4] += (start + (*high.add(i) - start) * mix) * *input.add(i * channels + channel);
        }
        *output.add(channel) = (sums[0] + sums[2]) + (sums[1] + sums[3]);
    }
}

impl Resampler {
    unsafe fn set_rate(&mut self, rate_in: u32, rate_out: u32) -> bool {
        let shared = common(rate_in, rate_out);
        let previous = self.rate_out;
        let (rate_in, rate_out) = (rate_in / shared, rate_out / shared);
        let table = table(table_for(rate_in, rate_out));
        if table.is_null() {
            return false;
        }
        self.table = table;
        self.rate_in = rate_in;
        self.rate_out = rate_out;
        self.step = (rate_in / rate_out) as usize;
        self.step_fraction = rate_in % rate_out;
        self.fraction = if previous == 0 {
            0
        } else {
            (self.fraction as u64 * rate_out as u64 / previous as u64) as u32
        };
        true
    }

    unsafe fn reset(&mut self) {
        self.position = LONGEST - 1;
        self.frames = LONGEST - 1;
        self.fraction = 0;
        core::ptr::write_bytes(self.history, 0, self.frames * self.channels);
    }

    unsafe fn half(&self) -> usize {
        (*self.table).half
    }

    unsafe fn required(&self, count: u64) -> u64 {
        if count == 0 {
            return 0;
        }
        let steps = (self.fraction as u64 + (count - 1) * self.step_fraction as u64) / self.rate_out as u64;
        let last = self.position as u64 + (count - 1) * self.step as u64 + steps;
        (last + self.half() as u64 + 1).saturating_sub(self.frames as u64)
    }

    unsafe fn expected(&self, input: u64) -> u64 {
        let available = self.frames as u64 + input;
        let first = (self.position + self.half() + 1) as u64;
        if available < first {
            return 0;
        }
        ((available - first + 1) * self.rate_out as u64 - 1 - self.fraction as u64) / self.rate_in as u64 + 1
    }

    unsafe fn ready(&self) -> usize {
        let first = self.position + self.half() + 1;
        if self.frames < first {
            return 0;
        }
        let room = (self.frames - first + 1) as u64;
        ((room * self.rate_out as u64 - 1 - self.fraction as u64) / self.rate_in as u64 + 1) as usize
    }

    unsafe fn discard(&mut self) {
        let keep = LONGEST - 1;
        if self.position <= keep {
            return;
        }
        let drop = (self.position - keep).min(self.frames);
        core::ptr::copy(self.history.add(drop * self.channels), self.history, (self.frames - drop) * self.channels);
        self.frames -= drop;
        self.position -= drop;
    }

    unsafe fn mix(&mut self, output: *mut f32, count: usize) {
        let table = &*self.table;
        let (taps, channels) = (table.taps, self.channels);
        let scale = PHASES as f64 / self.rate_out as f64;
        let both = stereo();
        for frame in 0..count {
            let place = (self.fraction as f64 * scale) as f32;
            let phase = (place.to_int_unchecked::<i32>() as usize).min(PHASES - 1);
            let mix = place - phase as f32;
            let low = table.values.add(phase * taps);
            let high = low.add(taps);
            let input = self.history.add((self.position + 1 - table.half) * channels);
            let out = output.add(frame * channels);
            if channels == 2 {
                (out as *mut [f32; 2]).write_unaligned(both(low, high, input, taps, mix));
            } else {
                any_channels(out, low, high, input, channels, taps, mix);
            }
            self.position += self.step;
            self.fraction += self.step_fraction;
            if self.fraction >= self.rate_out {
                self.fraction -= self.rate_out;
                self.position += 1;
            }
        }
    }

    unsafe fn process(&mut self, input: *const f32, available: u64, output: *mut f32, wanted: u64) -> (u64, u64) {
        let (mut consumed, mut written) = (0u64, 0u64);
        while written < wanted {
            let ready = self.ready();
            if ready == 0 {
                if consumed >= available {
                    break;
                }
                self.discard();
                let need = (self.position + self.half() + 1).saturating_sub(self.frames) as u64;
                let count = self.required(wanted - written).max(need);
                let count = count.min((CAPACITY - self.frames) as u64).min(available - consumed) as usize;
                if count == 0 {
                    break;
                }
                let target = self.history.add(self.frames * self.channels);
                if input.is_null() {
                    core::ptr::write_bytes(target, 0, count * self.channels);
                } else {
                    core::ptr::copy_nonoverlapping(input.add(consumed as usize * self.channels), target, count * self.channels);
                }
                self.frames += count;
                consumed += count as u64;
                continue;
            }
            let count = (ready as u64).min(wanted - written) as usize;
            if output.is_null() {
                let moved = self.fraction as u64 + count as u64 * self.step_fraction as u64;
                self.position += count * self.step + (moved / self.rate_out as u64) as usize;
                self.fraction = (moved % self.rate_out as u64) as u32;
            } else {
                let target = output.add(written as usize * self.channels);
                if self.rate_in == self.rate_out && self.fraction == 0 {
                    core::ptr::copy_nonoverlapping(self.history.add(self.position * self.channels), target, count * self.channels);
                    self.position += count;
                } else {
                    self.mix(target, count);
                }
            }
            written += count as u64;
        }
        (consumed, written)
    }
}

unsafe fn state<'a>(memory: *mut u8) -> &'a mut Resampler {
    &mut *(memory as *mut Resampler)
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_prepare() {
    for index in 0..RATIOS.len() {
        table(index);
    }
}

#[no_mangle]
pub extern "C" fn lime_rust_resampler_size(channels: u32) -> usize {
    HEADER + CAPACITY * channels as usize * core::mem::size_of::<f32>() + 64
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_init(memory: *mut u8, channels: u32, rate_in: u32, rate_out: u32) -> *mut u8 {
    if memory.is_null() || channels == 0 || rate_in == 0 || rate_out == 0 {
        return core::ptr::null_mut();
    }
    let memory = memory.add(memory.align_offset(64));
    (memory as *mut Resampler).write(Resampler {
        table: core::ptr::null(),
        channels: channels as usize,
        rate_in: 0,
        rate_out: 0,
        step: 0,
        step_fraction: 0,
        fraction: 0,
        position: 0,
        frames: 0,
        history: memory.add(HEADER) as *mut f32,
    });
    let resampler = state(memory);
    if !resampler.set_rate(rate_in, rate_out) {
        return core::ptr::null_mut();
    }
    resampler.reset();
    memory
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_process(memory: *mut u8, input: *const f32, count_in: *mut u64, output: *mut f32, count_out: *mut u64) {
    let available = if count_in.is_null() { 0 } else { *count_in };
    let wanted = if count_out.is_null() { 0 } else { *count_out };
    let (consumed, written) = state(memory).process(input, available, output, wanted);
    if !count_in.is_null() {
        *count_in = consumed;
    }
    if !count_out.is_null() {
        *count_out = written;
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_set_rate(memory: *mut u8, rate_in: u32, rate_out: u32) -> i32 {
    i32::from(rate_in != 0 && rate_out != 0 && state(memory).set_rate(rate_in, rate_out))
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_latency(memory: *mut u8, of_output: i32) -> u64 {
    let resampler = state(memory);
    let half = resampler.half() as u64;
    if of_output != 0 {
        half * resampler.rate_out as u64 / resampler.rate_in as u64
    } else {
        half
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_required(memory: *mut u8, output: u64) -> u64 {
    state(memory).required(output)
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_expected(memory: *mut u8, input: u64) -> u64 {
    state(memory).expected(input)
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_reset(memory: *mut u8) {
    state(memory).reset();
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_resampler_ahead(memory: *const u8) -> u32 {
    let resampler = memory as *const Resampler;
    let frames = core::ptr::read_volatile(core::ptr::addr_of!((*resampler).frames));
    let position = core::ptr::read_volatile(core::ptr::addr_of!((*resampler).position));
    let table = core::ptr::read_volatile(core::ptr::addr_of!((*resampler).table));
    frames.saturating_sub(position).min((*table).half + 1) as u32
}
