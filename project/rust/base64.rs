const STANDARD: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
const LINKS: &[u8; 64] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
const PAIRS: [[[u8; 2]; 4096]; 2] = [pairs(STANDARD), pairs(LINKS)];
static ENCODE: [[[u8; 2]; 4096]; 2] = PAIRS;
static DECODE: [u8; 256] = values();

const fn pairs(letters: &[u8; 64]) -> [[u8; 2]; 4096] {
    let mut table = [[0; 2]; 4096];
    let mut i = 0;
    while i < 4096 {
        table[i] = [letters[i >> 6], letters[i & 63]];
        i += 1;
    }
    table
}

const fn values() -> [u8; 256] {
    let mut table = [0xFF; 256];
    let mut i = 0;
    while i < 64 {
        table[STANDARD[i] as usize] = i as u8;
        table[LINKS[i] as usize] = i as u8;
        i += 1;
    }
    table
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_base64_encode(dest: *mut u8, source: *const u8, length: i32, links: i32, padding: i32) -> i32 {
    if dest.is_null() || source.is_null() || length < 0 {
        return -1;
    }
    let table = &ENCODE[usize::from(links != 0)];
    let source = core::slice::from_raw_parts(source, length as usize);
    let mut out = dest;
    let mut put = |value: usize| {
        (out as *mut [u8; 2]).write_unaligned(table[value & 4095]);
        out = out.add(2);
    };
    let whole = source.chunks_exact(3);
    let rest = whole.remainder();
    for group in whole {
        let value = ((group[0] as usize) << 16) | ((group[1] as usize) << 8) | group[2] as usize;
        put(value >> 12);
        put(value);
    }
    let letters = if links != 0 { LINKS } else { STANDARD };
    let mut single = |value: u8| {
        *out = value;
        out = out.add(1);
    };
    if let Some(first) = rest.first() {
        let value = ((*first as usize) << 16) | ((rest.get(1).copied().unwrap_or(0) as usize) << 8);
        single(letters[(value >> 18) & 63]);
        single(letters[(value >> 12) & 63]);
        if rest.len() == 2 {
            single(letters[(value >> 6) & 63]);
        } else if padding != 0 {
            single(b'=');
        }
        if padding != 0 {
            single(b'=');
        }
    }
    out.offset_from(dest) as i32
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_base64_decode(dest: *mut u8, source: *const u8, length: i32) -> i32 {
    if dest.is_null() || source.is_null() || length < 0 {
        return -1;
    }
    let source = core::slice::from_raw_parts(source, length as usize);
    let mut out = dest;
    let mut i = 0;
    while i + 4 <= source.len() {
        let a = DECODE[source[i] as usize];
        let b = DECODE[source[i + 1] as usize];
        let c = DECODE[source[i + 2] as usize];
        let d = DECODE[source[i + 3] as usize];
        if (a | b | c | d) & 0xC0 != 0 {
            break;
        }
        let value = ((a as u32) << 18) | ((b as u32) << 12) | ((c as u32) << 6) | d as u32;
        *out = (value >> 16) as u8;
        *out.add(1) = (value >> 8) as u8;
        *out.add(2) = value as u8;
        out = out.add(3);
        i += 4;
    }
    let mut value = 0u32;
    let mut bits = 0;
    let mut ended = false;
    for letter in &source[i..] {
        match letter {
            b' ' | b'\n' | b'\r' | b'\t' => continue,
            b'=' => {
                ended = true;
                continue;
            }
            _ => {}
        }
        let digit = DECODE[*letter as usize];
        if digit == 0xFF || ended {
            return -1;
        }
        value = (value << 6) | digit as u32;
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            *out = (value >> bits) as u8;
            out = out.add(1);
        }
    }
    out.offset_from(dest) as i32
}
