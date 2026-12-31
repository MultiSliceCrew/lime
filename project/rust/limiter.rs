const LOOK: usize = 64;
const MASK: usize = LOOK - 1;
const LIMIT: i32 = 1;
const CLIP: i32 = 2;

#[repr(C)]
pub struct Limiter {
    enabled: i32,
    ceiling: f32,
    release: f32,
    envelope: f32,
    total: f64,
    gain: f32,
    peak: f32,
    place: u32,
    quiet: u32,
    first: u32,
    last: u32,
    delay: [[f32; 2]; LOOK],
    smooth: [f32; LOOK],
    lows: [(f32, u32); LOOK * 2],
}

#[no_mangle]
pub extern "C" fn lime_rust_limiter_size() -> i32 {
    core::mem::size_of::<Limiter>() as i32
}

#[no_mangle]
pub extern "C" fn lime_rust_limiter_latency() -> i32 {
    LOOK as i32
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_limiter_init(memory: *mut Limiter, sample_rate: u32, release: f32) {
    let steps = (sample_rate as f32 * release).max(1.0);
    memory.write(Limiter {
        enabled: LIMIT,
        ceiling: 1.0,
        release: 1.0 / steps,
        envelope: 1.0,
        total: LOOK as f64,
        gain: 1.0,
        peak: 0.0,
        place: 0,
        quiet: LOOK as u32 * 4,
        first: 0,
        last: 0,
        delay: [[0.0; 2]; LOOK],
        smooth: [1.0; LOOK],
        lows: [(1.0, 0); LOOK * 2],
    });
}

fast! {
    fn highest(frames: *const f32, samples: usize) -> f32 {
        let mut top = [0f32; 16];
        let blocks = samples / 16;
        for block in 0..blocks {
            let values = (frames.add(block * 16) as *const [f32; 16]).read_unaligned();
            for i in 0..16 {
                let value = values[i].abs();
                top[i] = if value > top[i] { value } else { top[i] };
            }
        }
        let mut result = 0f32;
        for value in top {
            result = if value > result { value } else { result };
        }
        for i in blocks * 16..samples {
            let value = (*frames.add(i)).abs();
            result = if value > result { value } else { result };
        }
        result
    }
}

impl Limiter {
    unsafe fn delay_only(&mut self, frames: *mut [f32; 2], count: usize) {
        let mut place = self.place as usize;
        for i in 0..count {
            let slot = &mut self.delay[place & MASK];
            let frame = frames.add(i);
            let old = *slot;
            *slot = *frame;
            *frame = old;
            place = place.wrapping_add(1);
        }
        self.place = place as u32;
        self.gain = 1.0;
        if self.enabled == CLIP {
            for i in 0..count {
                let frame = *frames.add(i);
                *frames.add(i) = [frame[0].clamp(-1.0, 1.0), frame[1].clamp(-1.0, 1.0)];
            }
        }
    }

    unsafe fn limit(&mut self, frames: *mut [f32; 2], count: usize) {
        let mut lowest = 1.0f32;
        for i in 0..count {
            let frame = *frames.add(i);
            let (left, right) = (frame[0].abs(), frame[1].abs());
            let peak = if left > right { left } else { right };
            let needed = if peak > self.ceiling { self.ceiling / peak } else { 1.0 };
            let now = self.place;

            while self.last != self.first && self.lows[(self.last.wrapping_sub(1)) as usize % (LOOK * 2)].0 >= needed {
                self.last = self.last.wrapping_sub(1);
            }
            self.lows[self.last as usize % (LOOK * 2)] = (needed, now);
            self.last = self.last.wrapping_add(1);
            while now.wrapping_sub(self.lows[self.first as usize % (LOOK * 2)].1) > LOOK as u32 {
                self.first = self.first.wrapping_add(1);
            }

            let hold = self.lows[self.first as usize % (LOOK * 2)].0;
            self.envelope = if hold < self.envelope {
                hold
            } else {
                self.envelope + (hold - self.envelope) * self.release
            };
            if self.envelope > 0.999_99 {
                self.envelope = 1.0;
            }

            let slot = now as usize & MASK;
            self.total += self.envelope as f64 - self.smooth[slot] as f64;
            self.smooth[slot] = self.envelope;
            let gain = (self.total / LOOK as f64) as f32;
            let gain = if gain > 1.0 { 1.0 } else { gain };
            lowest = if gain < lowest { gain } else { lowest };

            let old = self.delay[slot];
            self.delay[slot] = frame;
            let ceiling = self.ceiling;
            *frames.add(i) = [(old[0] * gain).clamp(-ceiling, ceiling), (old[1] * gain).clamp(-ceiling, ceiling)];
            self.place = now.wrapping_add(1);
            self.quiet = if self.envelope >= 1.0 && needed >= 1.0 {
                self.quiet.saturating_add(1)
            } else {
                0
            };
        }
        self.gain = lowest;
        if self.quiet > LOOK as u32 * 2 {
            self.rest();
        }
    }

    fn rest(&mut self) {
        self.first = 0;
        self.last = 0;
        self.total = LOOK as f64;
        self.smooth = [1.0; LOOK];
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_limiter_process(memory: *mut Limiter, frames: *mut f32, count: u32) {
    let limiter = &mut *memory;
    let count = count as usize;
    let peak = highest(frames, count * 2);
    limiter.peak = if peak > limiter.peak { peak } else { limiter.peak };
    if !peak.is_finite() {
        for i in 0..count * 2 {
            if !(*frames.add(i)).is_finite() {
                *frames.add(i) = 0.0;
            }
        }
    }
    let frames = frames as *mut [f32; 2];
    let resting = limiter.quiet > LOOK as u32 * 2;
    if limiter.enabled != LIMIT || (resting && peak <= limiter.ceiling) {
        if !resting {
            limiter.rest();
            limiter.envelope = 1.0;
            limiter.quiet = LOOK as u32 * 4;
        }
        limiter.delay_only(frames, count);
    } else {
        limiter.limit(frames, count);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_limiter_set(memory: *mut Limiter, enabled: i32, ceiling: f32) {
    (*memory).enabled = enabled;
    (*memory).ceiling = if ceiling > 0.0 { ceiling } else { 1.0 };
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_limiter_gain(memory: *const Limiter) -> f32 {
    (*memory).gain
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_limiter_peak(memory: *mut Limiter) -> f32 {
    let peak = (*memory).peak;
    (*memory).peak = 0.0;
    peak
}
