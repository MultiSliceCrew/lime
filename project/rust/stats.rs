use crate::pixels::{load, unmultiply, unpack_any};

unsafe fn each(data: *const u8, stride: isize, width: usize, height: usize, format: i32, multiplied: bool, mut visit: impl FnMut(u32)) {
    for y in 0..height {
        let row = data.offset(y as isize * stride);
        for x in 0..width {
            let pixel = unpack_any(load(row.add(x * 4)), format);
            visit(if multiplied { unmultiply(pixel) } else { pixel });
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_histogram(data: *const u8, stride: i32, width: i32, height: i32, format: i32, multiplied: i32, counts: *mut i32) -> i32 {
    if data.is_null() || counts.is_null() || width <= 0 || height <= 0 {
        return 0;
    }
    let counts = core::slice::from_raw_parts_mut(counts, 1024);
    counts.fill(0);
    each(data, stride as isize, width as usize, height as usize, format, multiplied != 0, |pixel| {
        for channel in 0..4 {
            counts[channel * 256 + ((pixel >> (channel * 8)) & 0xFF) as usize] += 1;
        }
    });
    1
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_colors(
    data: *const u8,
    stride: i32,
    width: i32,
    height: i32,
    format: i32,
    multiplied: i32,
    ignore_dark: i32,
    result: *mut i32,
) -> i32 {
    if data.is_null() || result.is_null() || width <= 0 || height <= 0 {
        return 0;
    }
    let mut total = [0u64; 4];
    let Some(mut buckets) = crate::memory::Memory::<[u64; 4]>::new(4096) else {
        return 0;
    };
    each(data, stride as isize, width as usize, height as usize, format, multiplied != 0, |pixel| {
        let alpha = (pixel >> 24) as u64;
        if alpha == 0 {
            return;
        }
        let (red, green, blue) = (pixel & 0xFF, (pixel >> 8) & 0xFF, (pixel >> 16) & 0xFF);
        let parts = [red as u64 * alpha, green as u64 * alpha, blue as u64 * alpha, alpha];
        for (sum, part) in total.iter_mut().zip(parts) {
            *sum += part;
        }
        if ignore_dark != 0 && red.max(green).max(blue) < 40 {
            return;
        }
        let bucket = &mut buckets[((red >> 4) | ((green >> 4) << 4) | ((blue >> 4) << 8)) as usize];
        for (sum, part) in bucket.iter_mut().zip(parts) {
            *sum += part;
        }
    });
    let join = |sums: &[u64; 4]| -> i32 {
        if sums[3] == 0 {
            return -1;
        }
        let mean = |value: u64| ((value + sums[3] / 2) / sums[3]) as i32;
        (mean(sums[0]) << 16) | (mean(sums[1]) << 8) | mean(sums[2])
    };
    let mut best = &buckets[0];
    for bucket in buckets.iter() {
        if bucket[3] > best[3] {
            best = bucket;
        }
    }
    *result = join(&total);
    *result.add(1) = join(best);
    1
}
