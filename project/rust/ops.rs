use crate::memory::{parallel, Memory, Shared};
use crate::pixels::{byte, convert_row, load, multiply, pack_any, store, unmultiply, unpack_any, ARGB, BGRA};

#[derive(Clone, Copy)]
struct Area {
    data: *mut u8,
    stride: isize,
    offset: isize,
    format: i32,
    multiplied: bool,
}

unsafe impl Send for Area {}
unsafe impl Sync for Area {}

impl Area {
    unsafe fn read(data: *mut u8, params: *const f64) -> Self {
        Self {
            data,
            stride: *params as isize,
            offset: *params.add(1) as isize,
            format: *params.add(2) as i32,
            multiplied: *params.add(3) != 0.0,
        }
    }

    #[inline(always)]
    unsafe fn row(&self, y: usize) -> *mut u8 {
        self.data.offset(self.offset + y as isize * self.stride)
    }

    #[inline(always)]
    unsafe fn get(&self, row: *const u8, x: usize) -> u32 {
        let pixel = unpack_any(load(row.add(x * 4)), self.format);
        if self.multiplied {
            unmultiply(pixel)
        } else {
            pixel
        }
    }

    #[inline(always)]
    unsafe fn set(&self, row: *mut u8, x: usize, pixel: u32) {
        let pixel = if self.multiplied { multiply(pixel) } else { pixel };
        store(row.add(x * 4), pack_any(pixel, self.format));
    }
}

unsafe fn number(params: *const f64, index: usize) -> i32 {
    *params.add(index) as i64 as i32
}

unsafe fn size(params: *const f64, index: usize) -> usize {
    number(params, index).max(0) as usize
}

const TILE: usize = 32;

fast! {
    fn transform_rows(dest: *mut u8, source: *const u8, kind: i32, width: usize, height: usize, first: usize, last: usize) {
        let (to, from) = (dest as *mut u32, source as *const u32);
        match kind {
            0 | 2 => {
                for y in first..last {
                    let line = from.add(if kind == 2 { height - 1 - y } else { y } * width);
                    let place = to.add(y * width);
                    for x in 0..width {
                        place.add(x).write_unaligned(line.add(width - 1 - x).read_unaligned());
                    }
                }
            }
            1 => {
                for y in first..last {
                    core::ptr::copy_nonoverlapping(from.add((height - 1 - y) * width), to.add(y * width), width);
                }
            }
            _ => {
                let clockwise = kind == 3;
                let mut row = first;
                while row < last {
                    let row_end = (row + TILE).min(last);
                    let mut column = 0;
                    while column < height {
                        let column_end = (column + TILE).min(height);
                        for y in row..row_end {
                            let place = to.add(y * height);
                            for x in column..column_end {
                                let (source_x, source_y) = if clockwise { (y, height - 1 - x) } else { (width - 1 - y, x) };
                                place.add(x).write_unaligned(from.add(source_y * width + source_x).read_unaligned());
                            }
                        }
                        column = column_end;
                    }
                    row = row_end;
                }
            }
        }
    }
}

unsafe fn transform(dest: *mut u8, source: *const u8, params: *const f64) -> i32 {
    let kind = number(params, 0);
    let (width, height) = (size(params, 1), size(params, 2));
    let rows = if kind >= 3 { width } else { height };
    let (to, from) = (Shared(dest), Shared(source as *mut u8));
    parallel(rows, width * height, |first, last| {
        let (to, from) = (&to, &from);
        transform_rows(to.0, from.0, kind, width, height, first, last);
    });
    1
}

fast! {
    fn matrix_row(data: *mut u8, pixels: usize, format: i32, multiplied: bool, m: &[f32; 12]) {
        #[inline(always)]
        unsafe fn run<const FORMAT: i32, const MULTIPLIED: bool>(data: *mut u8, pixels: usize, m: &[f32; 12]) {
            for i in 0..pixels {
                let place = data.add(i * 4);
                let mut pixel = crate::pixels::unpack::<FORMAT>(load(place));
                if MULTIPLIED {
                    pixel = unmultiply(pixel);
                }
                let r = (pixel & 0xFF) as i32 as f32;
                let g = ((pixel >> 8) & 0xFF) as i32 as f32;
                let b = ((pixel >> 16) & 0xFF) as i32 as f32;
                let red = byte(r * m[0] + g * m[1] + b * m[2] + m[3]);
                let green = byte(r * m[4] + g * m[5] + b * m[6] + m[7]);
                let blue = byte(r * m[8] + g * m[9] + b * m[10] + m[11]);
                let mut result = red | (green << 8) | (blue << 16) | (pixel & 0xFF00_0000);
                if MULTIPLIED {
                    result = multiply(result);
                }
                store(place, crate::pixels::pack::<FORMAT>(result));
            }
        }
        match (format, multiplied) {
            (ARGB, true) => run::<ARGB, true>(data, pixels, m),
            (ARGB, false) => run::<ARGB, false>(data, pixels, m),
            (BGRA, true) => run::<BGRA, true>(data, pixels, m),
            (BGRA, false) => run::<BGRA, false>(data, pixels, m),
            (_, true) => run::<0, true>(data, pixels, m),
            (_, false) => run::<0, false>(data, pixels, m),
        }
    }
}

unsafe fn matrix(data: *mut u8, params: *const f64) -> i32 {
    let area = Area::read(data, params);
    let (width, height) = (size(params, 4), size(params, 5));
    let mut m = [0f32; 12];
    for (i, value) in m.iter_mut().enumerate() {
        *value = *params.add(6 + i) as f32;
    }
    let m = &m;
    parallel(height, width * height, move |first, last| {
        let area = area;
        for y in first..last {
            matrix_row(area.row(y), width, area.format, area.multiplied, m);
        }
    });
    1
}

unsafe fn channel(dest: Area, source: Area, params: *const f64) -> i32 {
    let (width, height) = (size(params, 8), size(params, 9));
    let (from, to) = (number(params, 10) * 8, number(params, 11) * 8);
    for y in 0..height {
        let (line, place) = (source.row(y), dest.row(y));
        for x in 0..width {
            let value = (source.get(line, x) >> from) & 0xFF;
            let pixel = dest.get(place, x);
            dest.set(place, x, (pixel & !(0xFF << to)) | (value << to));
        }
    }
    1
}

unsafe fn merge(dest: Area, source: Area, params: *const f64) -> i32 {
    let (width, height) = (size(params, 8), size(params, 9));
    let scales = [number(params, 10), number(params, 11), number(params, 12), number(params, 13)];
    for y in 0..height {
        let (line, place) = (source.row(y), dest.row(y));
        for x in 0..width {
            let (from, to) = (source.get(line, x), dest.get(place, x));
            let mut pixel = 0;
            for (i, scale) in scales.iter().enumerate() {
                let shift = i * 8;
                let mixed = ((from >> shift) & 0xFF) as i32 * *scale + ((to >> shift) & 0xFF) as i32 * (256 - *scale);
                pixel |= ((mixed / 256) as u32 & 0xFF) << shift;
            }
            dest.set(place, x, pixel);
        }
    }
    1
}

unsafe fn threshold(dest: Area, source: Area, params: *const f64) -> i32 {
    let (width, height) = (size(params, 8), size(params, 9));
    let operation = number(params, 10);
    let limit = number(params, 11) as u32;
    let color = (number(params, 12) as u32).swap_bytes();
    let mask = number(params, 13) as u32;
    let copy = number(params, 14) != 0;
    let mut hits = 0;
    for y in 0..height {
        let (line, place) = (source.row(y), dest.row(y));
        for x in 0..width {
            let pixel = source.get(line, x);
            let value = pixel.swap_bytes() & mask;
            let hit = match operation {
                0 => value != limit,
                1 => value == limit,
                2 => value < limit,
                3 => value <= limit,
                4 => value > limit,
                _ => value >= limit,
            };
            if hit {
                dest.set(place, x, color);
                hits += 1;
            } else if copy {
                dest.set(place, x, pixel);
            }
        }
    }
    hits
}

fast! {
    fn row_has(area: &Area, row: *const u8, first: usize, last: usize, mask: u32, color: u32, find: bool) -> bool {
        #[inline(always)]
        unsafe fn run(row: *const u8, first: usize, last: usize, change: impl Fn(u32) -> u32, mask: u32, color: u32, find: bool) -> bool {
            let mut x = first;
            while x < last {
                let end = (x + 64).min(last);
                let mut found = false;
                for i in x..end {
                    let pixel = change(load(row.add(i * 4)));
                    found |= ((pixel & mask) == color) == find;
                }
                if found {
                    return true;
                }
                x = end;
            }
            false
        }
        let format = area.format;
        match (format, area.multiplied) {
            (ARGB, true) => run(row, first, last, |p| unmultiply(p.rotate_right(8)), mask, color, find),
            (ARGB, false) => run(row, first, last, |p| p.rotate_right(8), mask, color, find),
            (BGRA, true) => run(row, first, last, |p| unmultiply(crate::pixels::swap_red_blue(p)), mask, color, find),
            (BGRA, false) => run(row, first, last, crate::pixels::swap_red_blue, mask, color, find),
            (_, true) => run(row, first, last, unmultiply, mask, color, find),
            (_, false) => run(row, first, last, |p| p, mask, color, find),
        }
    }
}

unsafe fn bounds(area: Area, params: *mut f64) -> i32 {
    let (width, height) = (size(params, 4), size(params, 5));
    let mask = (number(params, 6) as u32).swap_bytes();
    let color = (number(params, 7) as u32).swap_bytes();
    let find = number(params, 8) != 0;
    let hit = |x: usize, row: *const u8| ((area.get(row, x) & mask) == color) == find;
    let whole = |y: usize| row_has(&area, area.row(y), 0, width, mask, color, find);
    let (mut left, mut right, mut top, mut bottom) = (width + 1, 0, height + 1, 0);

    if let Some(first) = (0..height).find(|y| whole(*y)) {
        let last = (first..height).rev().find(|y| whole(*y)).unwrap_or(first);
        top = first;
        bottom = last;
        left = width;
        right = 0;
        for y in first..=last {
            let row = area.row(y);
            if row_has(&area, row, 0, left.min(width), mask, color, find) {
                if let Some(x) = (0..left.min(width)).find(|x| hit(*x, row)) {
                    left = x;
                }
            }
            if right + 1 < width && row_has(&area, row, right + 1, width, mask, color, find) {
                if let Some(x) = (right + 1..width).rev().find(|x| hit(*x, row)) {
                    right = x;
                }
            }
        }
    }

    *params = left as f64;
    *params.add(1) = right as f64;
    *params.add(2) = top as f64;
    *params.add(3) = bottom as f64;
    1
}

unsafe fn flood(area: Area, params: *const f64) -> i32 {
    let (width, height) = (size(params, 4), size(params, 5));
    let (x, y) = (number(params, 6), number(params, 7));
    let opaque = if number(params, 9) != 0 { 0xFF00_0000 } else { 0 };
    let color = (number(params, 8) as u32).swap_bytes() | opaque;
    if x < 0 || y < 0 || x as usize >= width || y as usize >= height {
        return 0;
    }
    let (x, y) = (x as usize, y as usize);
    let target = area.get(area.row(y), x) | opaque;
    if target == color {
        return 0;
    }
    let same = |x: usize, y: usize| area.get(area.row(y), x) | opaque == target;
    let Some(mut done) = Memory::<u8>::new(width * height) else {
        return -1;
    };
    let mut room = 1024;
    let Some(mut stack) = Memory::<(u32, u32)>::new(room) else {
        return -1;
    };
    let mut length = 1;
    let mut filled = 0;
    stack[0] = (x as u32, y as u32);
    while length > 0 {
        length -= 1;
        let (x, y) = (stack[length].0 as usize, stack[length].1 as usize);
        if done[y * width + x] != 0 || !same(x, y) {
            continue;
        }
        let mut left = x;
        while left > 0 && done[y * width + left - 1] == 0 && same(left - 1, y) {
            left -= 1;
        }
        let mut right = x + 1;
        while right < width && done[y * width + right] == 0 && same(right, y) {
            right += 1;
        }
        for i in left..right {
            done[y * width + i] = 1;
        }
        filled += (right - left) as i32;
        for next in [y.wrapping_sub(1), y + 1] {
            if next >= height {
                continue;
            }
            let mut inside = false;
            for i in left..right {
                let fits = done[next * width + i] == 0 && same(i, next);
                if fits && !inside {
                    if length == room {
                        let Some(mut larger) = Memory::<(u32, u32)>::new(room * 2) else {
                            return -1;
                        };
                        larger[..room].copy_from_slice(&stack);
                        stack = larger;
                        room *= 2;
                    }
                    stack[length] = (i as u32, next as u32);
                    length += 1;
                }
                inside = fits;
            }
        }
    }
    for y in 0..height {
        let row = area.row(y);
        for x in 0..width {
            if done[y * width + x] != 0 {
                area.set(row, x, color);
            }
        }
    }
    filled
}

unsafe fn convert(dest: Area, source: Area, params: *const f64) -> i32 {
    let (width, height) = (size(params, 8), size(params, 9));
    let opaque = number(params, 10) != 0;
    for y in 0..height {
        convert_row(
            dest.row(y),
            source.row(y),
            width,
            source.format,
            source.multiplied,
            dest.format,
            dest.multiplied,
            opaque,
        );
    }
    1
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_image(operation: i32, dest: *mut u8, source: *mut u8, params: *mut f64) -> i32 {
    if dest.is_null() || params.is_null() {
        return -1;
    }
    let single = matches!(operation, 1 | 5 | 6);
    if !single && source.is_null() {
        return -1;
    }
    match operation {
        0 => transform(dest, source, params),
        1 => matrix(dest, params),
        5 => bounds(Area::read(dest, params), params),
        6 => flood(Area::read(dest, params), params),
        2 | 3 | 4 | 7 => {
            let (to, from) = (Area::read(dest, params), Area::read(source, params.add(4)));
            match operation {
                2 => channel(to, from, params),
                3 => merge(to, from, params),
                4 => threshold(to, from, params),
                _ => convert(to, from, params),
            }
        }
        _ => -1,
    }
}
