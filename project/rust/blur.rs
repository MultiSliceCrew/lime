use crate::memory::{parallel, Memory, Shared};
use core::sync::atomic::{AtomicBool, Ordering};

static MULTIPLIERS: [u32; 257] = [
    1, 171, 205, 293, 57, 373, 79, 137, 241, 27, 391, 357, 41, 19, 283, 265, 497, 469, 443, 421, 25, 191, 365, 349, 335, 161, 155, 149, 9, 278, 269, 261, 505,
    245, 475, 231, 449, 437, 213, 415, 405, 395, 193, 377, 369, 361, 353, 345, 169, 331, 325, 319, 313, 307, 301, 37, 145, 285, 281, 69, 271, 267, 263, 259,
    509, 501, 493, 243, 479, 118, 465, 459, 113, 446, 55, 435, 429, 423, 209, 413, 51, 403, 199, 393, 97, 3, 379, 375, 371, 367, 363, 359, 355, 351, 347, 43,
    85, 337, 333, 165, 327, 323, 5, 317, 157, 311, 77, 305, 303, 75, 297, 294, 73, 289, 287, 71, 141, 279, 277, 275, 68, 135, 67, 133, 33, 262, 260, 129, 511,
    507, 503, 499, 495, 491, 61, 121, 481, 477, 237, 235, 467, 232, 115, 457, 227, 451, 7, 445, 221, 439, 218, 433, 215, 427, 425, 211, 419, 417, 207, 411,
    409, 203, 202, 401, 399, 396, 197, 49, 389, 387, 385, 383, 95, 189, 47, 187, 93, 185, 23, 183, 91, 181, 45, 179, 89, 177, 11, 175, 87, 173, 345, 343, 341,
    339, 337, 21, 167, 83, 331, 329, 327, 163, 81, 323, 321, 319, 159, 79, 315, 313, 39, 155, 309, 307, 153, 305, 303, 151, 75, 299, 149, 37, 295, 147, 73,
    291, 145, 289, 287, 143, 285, 71, 141, 281, 35, 279, 139, 69, 275, 137, 273, 17, 271, 135, 269, 267, 133, 265, 33, 263, 131, 261, 130, 259, 129, 257, 1,
];

static SHIFTS: [u32; 257] = [
    0, 9, 10, 11, 9, 12, 10, 11, 12, 9, 13, 13, 10, 9, 13, 13, 14, 14, 14, 14, 10, 13, 14, 14, 14, 13, 13, 13, 9, 14, 14, 14, 15, 14, 15, 14, 15, 15, 14, 15,
    15, 15, 14, 15, 15, 15, 15, 15, 14, 15, 15, 15, 15, 15, 15, 12, 14, 15, 15, 13, 15, 15, 15, 15, 16, 16, 16, 15, 16, 14, 16, 16, 14, 16, 13, 16, 16, 16, 15,
    16, 13, 16, 15, 16, 14, 9, 16, 16, 16, 16, 16, 16, 16, 16, 16, 13, 14, 16, 16, 15, 16, 16, 10, 16, 15, 16, 14, 16, 16, 14, 16, 16, 14, 16, 16, 14, 15, 16,
    16, 16, 14, 15, 14, 15, 13, 16, 16, 15, 17, 17, 17, 17, 17, 17, 14, 15, 17, 17, 16, 16, 17, 16, 15, 17, 16, 17, 11, 17, 16, 17, 16, 17, 16, 17, 17, 16, 17,
    17, 16, 17, 17, 16, 16, 17, 17, 17, 16, 14, 17, 17, 17, 17, 15, 16, 14, 16, 15, 16, 13, 16, 15, 16, 14, 16, 15, 16, 12, 16, 15, 16, 17, 17, 17, 17, 17, 13,
    16, 15, 17, 17, 17, 16, 15, 17, 17, 17, 16, 15, 17, 17, 14, 16, 17, 17, 16, 17, 17, 16, 15, 17, 16, 14, 17, 16, 15, 17, 16, 17, 17, 16, 17, 15, 16, 17, 14,
    17, 16, 15, 17, 16, 17, 13, 17, 16, 17, 17, 16, 17, 14, 17, 16, 17, 16, 17, 16, 17, 9,
];

const BLOCK: usize = 8;

fast! {
    fn turn_pixels(source: *const u8, dest: *mut u8, width: usize, height: usize, first: usize, last: usize) {
        let (from, to) = (source as *const u32, dest as *mut u32);
        let mut y = first;
        while y < last {
            let rows = (last - y).min(BLOCK);
            let mut x = 0;
            while x < width {
                let columns = (width - x).min(BLOCK);
                if rows == BLOCK && columns == BLOCK {
                    let mut block = [[0u32; BLOCK]; BLOCK];
                    for (i, line) in block.iter_mut().enumerate() {
                        *line = (from.add((y + i) * width + x) as *const [u32; BLOCK]).read_unaligned();
                    }
                    for i in 0..BLOCK {
                        let mut line = [0u32; BLOCK];
                        for j in 0..BLOCK {
                            line[j] = block[j][i];
                        }
                        (to.add((x + i) * height + y) as *mut [u32; BLOCK]).write_unaligned(line);
                    }
                } else {
                    for i in 0..rows {
                        for j in 0..columns {
                            to.add((x + j) * height + y + i).write_unaligned(from.add((y + i) * width + x + j).read_unaligned());
                        }
                    }
                }
                x += columns;
            }
            y += rows;
        }
    }
}

#[inline(always)]
fn turn_block(block: &mut [u64; 8]) {
    for i in 0..4 {
        let change = ((block[i] >> 32) ^ block[i + 4]) & 0x0000_0000_FFFF_FFFF;
        block[i] ^= change << 32;
        block[i + 4] ^= change;
    }
    for i in [0, 1, 4, 5] {
        let change = ((block[i] >> 16) ^ block[i + 2]) & 0x0000_FFFF_0000_FFFF;
        block[i] ^= change << 16;
        block[i + 2] ^= change;
    }
    for i in [0, 2, 4, 6] {
        let change = ((block[i] >> 8) ^ block[i + 1]) & 0x00FF_00FF_00FF_00FF;
        block[i] ^= change << 8;
        block[i + 1] ^= change;
    }
}

fast! {
    fn turn_bytes(source: *const u8, dest: *mut u8, width: usize, height: usize, first: usize, last: usize) {
        let mut y = first;
        while y < last {
            let rows = (last - y).min(BLOCK);
            let mut x = 0;
            while x < width {
                let columns = (width - x).min(BLOCK);
                if rows == BLOCK && columns == BLOCK {
                    let mut block = [0u64; 8];
                    for (i, line) in block.iter_mut().enumerate() {
                        *line = u64::from_le((source.add((y + i) * width + x) as *const u64).read_unaligned());
                    }
                    turn_block(&mut block);
                    for (i, line) in block.iter().enumerate() {
                        (dest.add((x + i) * height + y) as *mut u64).write_unaligned(line.to_le());
                    }
                } else {
                    for i in 0..rows {
                        for j in 0..columns {
                            *dest.add((x + j) * height + y + i) = *source.add((y + i) * width + x + j);
                        }
                    }
                }
                x += columns;
            }
            y += rows;
        }
    }
}

#[derive(Clone, Copy)]
struct Kernel {
    radius: usize,
    mul: u32,
    shift: u32,
}

impl Kernel {
    fn new(radius: i32) -> Option<Self> {
        if radius < 0 {
            return None;
        }
        let radius = (radius as usize).min(MULTIPLIERS.len() - 1);
        Some(Self {
            radius,
            mul: MULTIPLIERS[radius],
            shift: SHIFTS[radius],
        })
    }

    fn is_small(&self) -> bool {
        self.radius >= 1 && self.radius <= 127 && self.shift <= 16
    }
}

macro_rules! columns {
    ($name:ident, $sum:ty, $scale:expr) => {
        fast! {
            fn $name(source: *const u8, dest: *mut u8, stride: usize, first: usize, last: usize, height: usize, kernel: Kernel, sums: &mut [u32]) {
                let bottom = height - 1;
                let width = last - first;
                let radius = kernel.radius;
                let row = |y: usize| core::slice::from_raw_parts(source.add(y * stride + first), width);
                let sums = core::slice::from_raw_parts_mut(sums.as_mut_ptr() as *mut $sum, width);
                for (sum, value) in sums.iter_mut().zip(row(0)) {
                    *sum = (radius as $sum + 1) * *value as $sum;
                }
                for y in 1..=radius {
                    for (sum, value) in sums.iter_mut().zip(row(y.min(bottom))) {
                        *sum += *value as $sum;
                    }
                }
                for y in 0..height {
                    let next = row((y + radius + 1).min(bottom));
                    let old = row(y.saturating_sub(radius));
                    let line = core::slice::from_raw_parts_mut(dest.add(y * stride + first), width);
                    for (((place, sum), added), removed) in line.iter_mut().zip(sums.iter_mut()).zip(next).zip(old) {
                        *place = $scale(*sum, kernel);
                        *sum = sum.wrapping_add(*added as $sum).wrapping_sub(*removed as $sum);
                    }
                }
            }
        }
    };
}

columns!(
    columns_small,
    u16,
    |sum: u16, kernel: Kernel| ((sum as u32 * ((kernel.mul << (16 - kernel.shift)) as u16) as u32) >> 16) as u8
);
columns!(columns_large, u32, |sum: u32, kernel: Kernel| (sum.wrapping_mul(kernel.mul) >> kernel.shift)
    as u8);

unsafe fn blur_columns(source: *const u8, dest: *mut u8, stride: usize, height: usize, kernel: Kernel, sums: Shared<u32>) {
    let (from, to) = (Shared(source as *mut u8), Shared(dest));
    parallel(stride.div_ceil(64), stride * height, |first, last| {
        let (from, to, sums) = (&from, &to, &sums);
        let start = first * 64;
        let end = (last * 64).min(stride);
        let sums = sums.slice(start, end - start);
        if kernel.is_small() {
            columns_small(from.0, to.0, stride, start, end, height, kernel, sums);
        } else {
            columns_large(from.0, to.0, stride, start, end, height, kernel, sums);
        }
    });
}

unsafe fn blur_rows(source: *const u8, dest: *mut u8, width: usize, height: usize, size: usize, kernel: Kernel) -> bool {
    let strip = 64 / size;
    let (from, to) = (Shared(source as *mut u8), Shared(dest));
    let failed = AtomicBool::new(false);
    parallel(height.div_ceil(strip), width * height * size, |first, last| {
        let (from, to) = (&from, &to);
        let (Some(mut before), Some(mut after), Some(mut sums)) = (Memory::<u8>::new(width * 64), Memory::<u8>::new(width * 64), Memory::<u32>::new(64)) else {
            failed.store(true, Ordering::Relaxed);
            return;
        };
        let (before, after) = (before.as_mut_ptr(), after.as_mut_ptr());
        for part in first..last {
            let top = part * strip;
            let rows = strip.min(height - top);
            let start = top * width * size;
            let bytes = rows * size;
            if size == 4 {
                turn_pixels(from.0.add(start), before, width, rows, 0, rows);
            } else {
                turn_bytes(from.0.add(start), before, width, rows, 0, rows);
            }
            if kernel.is_small() {
                columns_small(before, after, bytes, 0, bytes, width, kernel, &mut sums);
            } else {
                columns_large(before, after, bytes, 0, bytes, width, kernel, &mut sums);
            }
            if size == 4 {
                turn_pixels(after, to.0.add(start), rows, width, 0, width);
            } else {
                turn_bytes(after, to.0.add(start), rows, width, 0, width);
            }
        }
    });
    !failed.load(Ordering::Relaxed)
}

fast! {
    fn clean(data: *mut u8, pixels: usize, restore: bool) {
        let data = data as *mut u32;
        if restore {
            for i in 0..pixels {
                let pixel = u32::from_le(data.add(i).read_unaligned());
                let alpha = pixel >> 24;
                let divisor = if alpha == 0 { 1.0 } else { alpha as i32 as f32 };
                let channel = |shift: u32| {
                    let value = (((pixel >> shift) & 0xFF) * 255) as i32 as f32 / divisor;
                    let value = if value > 255.0 { 255.0 } else { value };
                    (value.to_int_unchecked::<i32>() as u32) << shift
                };
                let result = channel(0) | channel(8) | channel(16) | (alpha << 24);
                data.add(i).write_unaligned(if alpha == 0 { 0 } else { result }.to_le());
            }
        } else {
            for i in 0..pixels {
                let pixel = u32::from_le(data.add(i).read_unaligned());
                data.add(i).write_unaligned(if pixel >> 24 == 0 { 0 } else { pixel }.to_le());
            }
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_stack_blur(data: *mut u8, width: i32, height: i32, radius_x: i32, radius_y: i32, iterations: i32) -> i32 {
    let (Some(across), Some(down)) = (Kernel::new(radius_x), Kernel::new(radius_y)) else {
        return 0;
    };
    if width <= 0 || height <= 0 {
        return 0;
    }
    let (width, height) = (width as usize, height as usize);
    let (Some(mut middle), Some(mut sums)) = (Memory::<u8>::new(width * height * 4), Memory::<u32>::new(width * 4)) else {
        return 0;
    };
    let (middle, sums) = (middle.as_mut_ptr(), Shared(sums.as_mut_ptr()));
    for step in (0..iterations.clamp(1, 3)).rev() {
        if !blur_rows(data, middle, width, height, 4, across) {
            return 0;
        }
        blur_columns(middle, data, width * 4, height, down, sums);
        clean(data, width * height, step == 0);
    }
    1
}

fast! {
    fn take_alpha(dest: *mut u8, source: *const u8, pixels: usize, shift: u32) {
        let source = source as *const u32;
        for i in 0..pixels {
            *dest.add(i) = (u32::from_le(source.add(i).read_unaligned()) >> shift) as u8;
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_blur_alpha(
    data: *mut u8,
    width: i32,
    height: i32,
    alpha_offset: i32,
    radius_x: i32,
    radius_y: i32,
    iterations: i32,
    palette: *const u8,
) -> i32 {
    let (Some(across), Some(down)) = (Kernel::new(radius_x), Kernel::new(radius_y)) else {
        return 0;
    };
    if data.is_null() || palette.is_null() || width <= 0 || height <= 0 {
        return 0;
    }
    let (width, height) = (width as usize, height as usize);
    let pixels = width * height;
    let (Some(mut first), Some(mut second), Some(mut sums)) = (Memory::<u8>::new(pixels), Memory::<u8>::new(pixels), Memory::<u32>::new(width)) else {
        return 0;
    };
    let (first, second, sums) = (first.as_mut_ptr(), second.as_mut_ptr(), Shared(sums.as_mut_ptr()));
    let mut colors = [0u32; 256];
    core::ptr::copy_nonoverlapping(palette, colors.as_mut_ptr() as *mut u8, 1024);
    take_alpha(first, data, pixels, alpha_offset as u32 * 8);
    for _ in 0..iterations.clamp(1, 3) {
        if !blur_rows(first, second, width, height, 1, across) {
            return 0;
        }
        blur_columns(second, first, width, height, down, sums);
    }
    let target = data as *mut u32;
    for i in 0..pixels {
        target.add(i).write_unaligned(colors[*first.add(i) as usize]);
    }
    1
}
