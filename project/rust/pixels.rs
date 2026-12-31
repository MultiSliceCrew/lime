pub const RGBA: i32 = 0;
pub const ARGB: i32 = 1;
pub const BGRA: i32 = 2;
pub const ABGR: i32 = 3;

#[inline(always)]
pub unsafe fn load(data: *const u8) -> u32 {
    u32::from_le((data as *const u32).read_unaligned())
}

#[inline(always)]
pub unsafe fn store(data: *mut u8, pixel: u32) {
    (data as *mut u32).write_unaligned(pixel.to_le())
}

#[inline(always)]
pub fn swap_red_blue(pixel: u32) -> u32 {
    (pixel & 0xFF00_FF00) | ((pixel & 0xFF) << 16) | ((pixel >> 16) & 0xFF)
}

#[inline(always)]
pub fn unpack<const FORMAT: i32>(pixel: u32) -> u32 {
    match FORMAT {
        ARGB => pixel.rotate_right(8),
        BGRA => swap_red_blue(pixel),
        ABGR => pixel.swap_bytes(),
        _ => pixel,
    }
}

#[inline(always)]
pub fn pack<const FORMAT: i32>(pixel: u32) -> u32 {
    match FORMAT {
        ARGB => pixel.rotate_left(8),
        BGRA => swap_red_blue(pixel),
        ABGR => pixel.swap_bytes(),
        _ => pixel,
    }
}

#[inline(always)]
fn scale(value: u32, alpha: u32) -> u32 {
    let product = value * alpha + 128;
    (product + (product >> 8)) >> 8
}

#[inline(always)]
pub fn multiply(pixel: u32) -> u32 {
    let alpha = pixel >> 24;
    let red = scale(pixel & 0xFF, alpha);
    let green = scale((pixel >> 8) & 0xFF, alpha);
    let blue = scale((pixel >> 16) & 0xFF, alpha);
    red | (green << 8) | (blue << 16) | (alpha << 24)
}

#[inline(always)]
fn divide(value: u32, half: u32, scale: f32) -> u32 {
    let result = (value * 255 + half) as i32 as f32 * scale + 0.001;
    let result = if result > 255.0 { 255.0 } else { result };
    unsafe { result.to_int_unchecked::<i32>() as u32 }
}

#[inline(always)]
pub fn unmultiply(pixel: u32) -> u32 {
    let alpha = pixel >> 24;
    let divisor = if alpha == 0 { 255 } else { alpha };
    let half = divisor >> 1;
    let scale = 1.0 / divisor as i32 as f32;
    let red = divide(pixel & 0xFF, half, scale);
    let green = divide((pixel >> 8) & 0xFF, half, scale);
    let blue = divide((pixel >> 16) & 0xFF, half, scale);
    red | (green << 8) | (blue << 16) | (alpha << 24)
}

fast! {
    fn multiply_low(data: *mut u8, pixels: usize) {
        let data = data as *mut u32;
        for i in 0..pixels {
            let pixel = data.add(i);
            pixel.write_unaligned(multiply(pixel.read_unaligned()));
        }
    }
}

fast! {
    fn multiply_high(data: *mut u8, pixels: usize) {
        let data = data as *mut u32;
        for i in 0..pixels {
            let pixel = data.add(i);
            pixel.write_unaligned(multiply(pixel.read_unaligned().rotate_right(8)).rotate_left(8));
        }
    }
}

fast! {
    fn unmultiply_low(data: *mut u8, pixels: usize) {
        let data = data as *mut u32;
        for i in 0..pixels {
            let pixel = data.add(i);
            pixel.write_unaligned(unmultiply(pixel.read_unaligned()));
        }
    }
}

fast! {
    fn unmultiply_high(data: *mut u8, pixels: usize) {
        let data = data as *mut u32;
        for i in 0..pixels {
            let pixel = data.add(i);
            pixel.write_unaligned(unmultiply(pixel.read_unaligned().rotate_right(8)).rotate_left(8));
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_multiply_alpha(data: *mut u8, pixels: i32, format: i32) {
    let pixels = pixels.max(0) as usize;
    if format == ARGB {
        multiply_high(data, pixels);
    } else {
        multiply_low(data, pixels);
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_unmultiply_alpha(data: *mut u8, pixels: i32, format: i32) {
    let pixels = pixels.max(0) as usize;
    if format == ARGB {
        unmultiply_high(data, pixels);
    } else {
        unmultiply_low(data, pixels);
    }
}

fast! {
    fn convert_row_inner(dest: *mut u8, source: *const u8, width: usize, from: i32, to: i32, change: i32, opaque: u32) {
        #[inline(always)]
        unsafe fn run<const FROM: i32, const TO: i32, const CHANGE: i32>(dest: *mut u8, source: *const u8, width: usize, opaque: u32) {
            for i in 0..width {
                let mut pixel = unpack::<FROM>(load(source.add(i * 4)));
                if CHANGE & 1 != 0 {
                    pixel = unmultiply(pixel);
                }
                pixel |= opaque;
                if CHANGE & 2 != 0 {
                    pixel = multiply(pixel);
                }
                store(dest.add(i * 4), pack::<TO>(pixel));
            }
        }

        #[inline(always)]
        unsafe fn target<const FROM: i32, const TO: i32>(dest: *mut u8, source: *const u8, width: usize, change: i32, opaque: u32) {
            match change {
                0 => run::<FROM, TO, 0>(dest, source, width, opaque),
                1 => run::<FROM, TO, 1>(dest, source, width, opaque),
                2 => run::<FROM, TO, 2>(dest, source, width, opaque),
                _ => run::<FROM, TO, 3>(dest, source, width, opaque),
            }
        }

        #[inline(always)]
        unsafe fn origin<const FROM: i32>(dest: *mut u8, source: *const u8, width: usize, to: i32, change: i32, opaque: u32) {
            match to {
                ARGB => target::<FROM, ARGB>(dest, source, width, change, opaque),
                BGRA => target::<FROM, BGRA>(dest, source, width, change, opaque),
                ABGR => target::<FROM, ABGR>(dest, source, width, change, opaque),
                _ => target::<FROM, RGBA>(dest, source, width, change, opaque),
            }
        }

        match from {
            ARGB => origin::<ARGB>(dest, source, width, to, change, opaque),
            BGRA => origin::<BGRA>(dest, source, width, to, change, opaque),
            ABGR => origin::<ABGR>(dest, source, width, to, change, opaque),
            _ => origin::<RGBA>(dest, source, width, to, change, opaque),
        }
    }
}

pub unsafe fn convert_row(dest: *mut u8, source: *const u8, width: usize, from: i32, from_multiplied: bool, to: i32, to_multiplied: bool, opaque: bool) {
    let same = from == to && from_multiplied == to_multiplied && !opaque;
    if same {
        core::ptr::copy(source, dest, width * 4);
        return;
    }
    let change = if from_multiplied == to_multiplied && !opaque {
        0
    } else {
        i32::from(from_multiplied) | (i32::from(to_multiplied) << 1)
    };
    convert_row_inner(dest, source, width, from, to, change, if opaque { 0xFF00_0000 } else { 0 });
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_set_format(data: *mut u8, pixels: i32, from: i32, to: i32) {
    if from == to || pixels <= 0 {
        return;
    }
    convert_row(data, data, pixels as usize, from, false, to, false, false);
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_convert(
    dest: *mut u8,
    dest_stride: i32,
    dest_offset: i32,
    dest_format: i32,
    dest_multiplied: i32,
    source: *const u8,
    source_stride: i32,
    source_offset: i32,
    source_format: i32,
    source_multiplied: i32,
    width: i32,
    height: i32,
) {
    if width <= 0 {
        return;
    }
    for y in 0..height as isize {
        convert_row(
            dest.offset(dest_offset as isize + y * dest_stride as isize),
            source.offset(source_offset as isize + y * source_stride as isize),
            width as usize,
            source_format,
            source_multiplied != 0,
            dest_format,
            dest_multiplied != 0,
            false,
        );
    }
}

pub fn pack_any(pixel: u32, format: i32) -> u32 {
    match format {
        ARGB => pack::<ARGB>(pixel),
        BGRA => pack::<BGRA>(pixel),
        ABGR => pack::<ABGR>(pixel),
        _ => pixel,
    }
}

pub fn unpack_any(pixel: u32, format: i32) -> u32 {
    match format {
        ARGB => unpack::<ARGB>(pixel),
        BGRA => unpack::<BGRA>(pixel),
        ABGR => unpack::<ABGR>(pixel),
        _ => pixel,
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_fill_rect(data: *mut u8, stride: i32, offset: i32, width: i32, height: i32, rgba: u32, format: i32, multiplied: i32) {
    if width <= 0 || height <= 0 {
        return;
    }
    let mut pixel = rgba.swap_bytes();
    if multiplied != 0 {
        pixel = multiply(pixel);
    }
    let pixel = pack_any(pixel, format).to_le();
    for y in 0..height as isize {
        let row = data.offset(offset as isize + y * stride as isize) as *mut u32;
        for x in 0..width as usize {
            row.add(x).write_unaligned(pixel);
        }
    }
}

#[inline(always)]
unsafe fn recolor<const FORMAT: i32>(row: *mut u8, width: usize, multiplied: bool, tables: &[u8; 1024]) {
    for x in 0..width {
        let place = row.add(x * 4);
        let mut pixel = unpack::<FORMAT>(load(place));
        let alpha = pixel >> 24;
        if multiplied && alpha != 0 && alpha != 255 {
            pixel = unmultiply(pixel);
        }
        let red = tables[(pixel & 0xFF) as usize] as u32;
        let green = tables[256 + ((pixel >> 8) & 0xFF) as usize] as u32;
        let blue = tables[512 + ((pixel >> 16) & 0xFF) as usize] as u32;
        let alpha = tables[768 + (pixel >> 24) as usize] as u32;
        pixel = red | (green << 8) | (blue << 16) | (alpha << 24);
        if multiplied {
            pixel = multiply(pixel);
        }
        store(place, pack::<FORMAT>(pixel));
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_color_transform(
    data: *mut u8,
    stride: i32,
    offset: i32,
    width: i32,
    height: i32,
    format: i32,
    multiplied: i32,
    tables: *const u8,
) {
    if width <= 0 {
        return;
    }
    let tables = &*(tables as *const [u8; 1024]);
    for y in 0..height as isize {
        let row = data.offset(offset as isize + y * stride as isize);
        match format {
            ARGB => recolor::<ARGB>(row, width as usize, multiplied != 0, tables),
            BGRA => recolor::<BGRA>(row, width as usize, multiplied != 0, tables),
            _ => recolor::<RGBA>(row, width as usize, multiplied != 0, tables),
        }
    }
}

#[inline(always)]
fn split(pixel: u32) -> [f32; 4] {
    [
        (pixel & 0xFF) as i32 as f32,
        ((pixel >> 8) & 0xFF) as i32 as f32,
        ((pixel >> 16) & 0xFF) as i32 as f32,
        (pixel >> 24) as i32 as f32,
    ]
}

#[inline(always)]
pub fn byte(value: f32) -> u32 {
    let value = value + 0.5;
    let value = if value > 255.0 { 255.0 } else { value };
    let value = if value < 0.0 { 0.0 } else { value };
    unsafe { value.to_int_unchecked::<i32>() as u32 }
}

#[inline(always)]
fn over(source: u32, dest: u32, source_multiplied: bool, dest_multiplied: bool) -> u32 {
    let s = split(source);
    let d = split(dest);
    let source_alpha = s[3] * (1.0 / 255.0);
    let source_scale = if source_multiplied { 1.0 } else { source_alpha };
    let rest = 1.0 - source_alpha;
    let dest_scale = if dest_multiplied { rest } else { d[3] * (1.0 / 255.0) * rest };
    let alpha = s[3] + d[3] * rest;
    let restore = if dest_multiplied {
        1.0
    } else {
        255.0 / if alpha == 0.0 { 1.0 } else { alpha }
    };
    let red = byte((s[0] * source_scale + d[0] * dest_scale) * restore);
    let green = byte((s[1] * source_scale + d[1] * dest_scale) * restore);
    let blue = byte((s[2] * source_scale + d[2] * dest_scale) * restore);
    let mixed = red | (green << 8) | (blue << 16) | (byte(alpha) << 24);
    if source >> 24 == 0 && dest >> 24 != 0 {
        dest
    } else {
        mixed
    }
}

fast! {
    fn blend_row(dest: *mut u8, source: *const u8, width: usize, from: i32, from_multiplied: bool, to: i32, to_multiplied: bool) {
        #[inline(always)]
        unsafe fn run<const FROM: i32, const TO: i32, const FM: bool, const TM: bool>(dest: *mut u8, source: *const u8, width: usize) {
            for i in 0..width {
                let place = dest.add(i * 4);
                let s = unpack::<FROM>(load(source.add(i * 4)));
                let d = unpack::<TO>(load(place));
                store(place, pack::<TO>(over(s, d, FM, TM)));
            }
        }

        #[inline(always)]
        unsafe fn alphas<const FROM: i32, const TO: i32>(dest: *mut u8, source: *const u8, width: usize, fm: bool, tm: bool) {
            match (fm, tm) {
                (true, true) => run::<FROM, TO, true, true>(dest, source, width),
                (true, false) => run::<FROM, TO, true, false>(dest, source, width),
                (false, true) => run::<FROM, TO, false, true>(dest, source, width),
                (false, false) => run::<FROM, TO, false, false>(dest, source, width),
            }
        }

        #[inline(always)]
        unsafe fn origin<const FROM: i32>(dest: *mut u8, source: *const u8, width: usize, to: i32, fm: bool, tm: bool) {
            match to {
                ARGB => alphas::<FROM, ARGB>(dest, source, width, fm, tm),
                BGRA => alphas::<FROM, BGRA>(dest, source, width, fm, tm),
                _ => alphas::<FROM, RGBA>(dest, source, width, fm, tm),
            }
        }

        match from {
            ARGB => origin::<ARGB>(dest, source, width, to, from_multiplied, to_multiplied),
            BGRA => origin::<BGRA>(dest, source, width, to, from_multiplied, to_multiplied),
            _ => origin::<RGBA>(dest, source, width, to, from_multiplied, to_multiplied),
        }
    }
}

#[no_mangle]
pub unsafe extern "C" fn lime_image_util_blend(
    dest: *mut u8,
    dest_stride: i32,
    dest_offset: i32,
    dest_format: i32,
    dest_multiplied: i32,
    source: *const u8,
    source_stride: i32,
    source_offset: i32,
    source_format: i32,
    source_multiplied: i32,
    width: i32,
    height: i32,
) {
    if width <= 0 {
        return;
    }
    for y in 0..height as isize {
        blend_row(
            dest.offset(dest_offset as isize + y * dest_stride as isize),
            source.offset(source_offset as isize + y * source_stride as isize),
            width as usize,
            source_format,
            source_multiplied != 0,
            dest_format,
            dest_multiplied != 0,
        );
    }
}
