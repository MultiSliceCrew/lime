use crate::memory::{parallel, Memory, Shared};

#[derive(Clone, Copy)]
struct Span {
    first: u32,
    count: u32,
    start: usize,
}

struct Weights {
    spans: Memory<Span>,
    values: Memory<f32>,
    longest: usize,
}

fn ceil(value: f64) -> i64 {
    let whole = value as i64;
    if (whole as f64) < value {
        whole + 1
    } else {
        whole
    }
}

fn floor(value: f64) -> i64 {
    let whole = value as i64;
    if (whole as f64) > value {
        whole - 1
    } else {
        whole
    }
}

fn weigh(from: usize, to: usize) -> Option<Weights> {
    let scale = from as f64 / to as f64;
    let support = if scale > 1.0 { scale } else { 1.0 };
    let stride = ceil(support) as usize * 2 + 2;
    let mut spans = Memory::<Span>::new(to)?;
    let mut values = Memory::<f32>::new(stride.checked_mul(to)?)?;
    let mut longest = 0;
    for i in 0..to {
        let center = (i as f64 + 0.5) * scale;
        let first = floor(center - support).max(0) as usize;
        let last = (ceil(center + support) as usize).min(from);
        let count = last - first;
        let start = i * stride;
        let row = &mut values[start..start + count];
        let mut total = 0.0;
        for (j, value) in row.iter_mut().enumerate() {
            let distance = (first + j) as f64 + 0.5 - center;
            let distance = if distance < 0.0 { -distance } else { distance };
            let weight = 1.0 - distance / support;
            let weight = if weight < 0.0 { 0.0 } else { weight };
            *value = weight as f32;
            total += weight;
        }
        for value in row.iter_mut() {
            *value = (*value as f64 / total) as f32;
        }
        longest = longest.max(count);
        spans[i] = Span {
            first: first as u32,
            count: count as u32,
            start,
        };
    }
    Some(Weights { spans, values, longest })
}

fast! {
    fn shrink_row(dest: &mut [f32], source: *const u8, columns: &Weights, alpha_first: bool, multiplied: bool) {
        #[inline(always)]
        unsafe fn run<const ALPHA_FIRST: bool, const MULTIPLIED: bool>(dest: &mut [f32], source: *const u8, columns: &Weights) {
            for (place, span) in dest.chunks_exact_mut(4).zip(columns.spans.iter()) {
                let weights = columns.values.get_unchecked(span.start..span.start + span.count as usize);
                let from = source.add(span.first as usize * 4) as *const [u8; 4];
                let mut sum = [0f32; 4];
                for (i, weight) in weights.iter().enumerate() {
                    let pixel = from.add(i).read();
                    let alpha = pixel[if ALPHA_FIRST { 0 } else { 3 }];
                    let mut scales = [*weight; 4];
                    if !MULTIPLIED {
                        let mut fade = [alpha as i32 as f32 * (1.0 / 255.0); 4];
                        fade[if ALPHA_FIRST { 0 } else { 3 }] = 1.0;
                        for (scale, fade) in scales.iter_mut().zip(fade) {
                            *scale *= fade;
                        }
                    }
                    let mut values = [0f32; 4];
                    for (value, byte) in values.iter_mut().zip(pixel) {
                        *value = byte as i32 as f32;
                    }
                    for channel in 0..4 {
                        sum[channel] += values[channel] * scales[channel];
                    }
                }
                place.copy_from_slice(&if ALPHA_FIRST { [sum[1], sum[2], sum[3], sum[0]] } else { sum });
            }
        }
        match (alpha_first, multiplied) {
            (true, true) => run::<true, true>(dest, source, columns),
            (true, false) => run::<true, false>(dest, source, columns),
            (false, true) => run::<false, true>(dest, source, columns),
            (false, false) => run::<false, false>(dest, source, columns),
        }
    }
}

fast! {
    fn add_row(sums: &mut [f32], values: &[f32], weight: f32) {
        for (sum, value) in sums.iter_mut().zip(values) {
            *sum += *value * weight;
        }
    }
}

fast! {
    fn finish_row(dest: *mut u8, sums: &[f32], alpha_first: bool, multiplied: bool) {
        for (i, sum) in sums.chunks_exact(4).enumerate() {
            let alpha = (sum[3] + 0.5).to_int_unchecked::<i32>();
            let scale = if multiplied { 1.0 } else if alpha > 0 { 255.0 / sum[3] } else { 0.0 };
            let limit = if multiplied { alpha } else { 255 };
            let red = (sum[0] * scale + 0.5).to_int_unchecked::<i32>().min(limit) as u32 & 0xFF;
            let green = (sum[1] * scale + 0.5).to_int_unchecked::<i32>().min(limit) as u32 & 0xFF;
            let blue = (sum[2] * scale + 0.5).to_int_unchecked::<i32>().min(limit) as u32 & 0xFF;
            let pixel = red | (green << 8) | (blue << 16) | ((alpha.min(255) as u32) << 24);
            let pixel = if alpha_first { pixel.rotate_left(8) } else { pixel };
            (dest as *mut u32).add(i).write_unaligned(pixel.to_le());
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_resize(dest: *mut u8, source: *const u8, params: *const i32) -> i32 {
    if dest.is_null() || source.is_null() {
        return 0;
    }
    let params = &*(params as *const [i32; 8]);
    let [dest_width, dest_height, source_width, source_offset, width, height, alpha_offset, multiplied] = *params;
    if dest_width <= 0 || dest_height <= 0 || width <= 0 || height <= 0 {
        return 0;
    }
    let (dest_width, dest_height, width, height) = (dest_width as usize, dest_height as usize, width as usize, height as usize);
    let stride = source_width as usize * 4;
    let alpha_first = alpha_offset == 0;
    let multiplied = multiplied != 0;
    let (Some(columns), Some(rows)) = (weigh(width, dest_width), weigh(height, dest_height)) else {
        return 0;
    };
    let from = Shared(source.add(source_offset as usize * 4) as *mut u8);
    let to = Shared(dest);
    let failed = core::sync::atomic::AtomicBool::new(false);
    let row_size = dest_width * 4;

    parallel(dest_height, dest_width * dest_height + width * height, |first, last| {
        let (from, to) = (&from, &to);
        let slots = rows.longest;
        let (Some(mut memory), Some(mut sums), Some(mut cached)) =
            (Memory::<f32>::new(row_size * slots), Memory::<f32>::new(row_size), Memory::<u32>::new(slots))
        else {
            failed.store(true, core::sync::atomic::Ordering::Relaxed);
            return;
        };
        for y in first..last {
            let span = rows.spans[y];
            sums.fill(0.0);
            for i in 0..span.count as usize {
                let row = span.first as usize + i;
                let slot = row % slots;
                let weight = rows.values[span.start + i];
                let values = &mut memory[slot * row_size..(slot + 1) * row_size];
                if cached[slot] != row as u32 + 1 {
                    shrink_row(values, from.0.add(stride * row), &columns, alpha_first, multiplied);
                    cached[slot] = row as u32 + 1;
                }
                add_row(&mut sums, values, weight);
            }
            finish_row(to.0.add(y * row_size), &sums, alpha_first, multiplied);
        }
    });
    i32::from(!failed.load(core::sync::atomic::Ordering::Relaxed))
}
