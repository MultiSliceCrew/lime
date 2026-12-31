use core::mem::size_of;

const MD5: i32 = 0;
const SHA1: i32 = 1;
const SHA256: i32 = 2;
const XXH64: i32 = 3;

#[repr(C, align(8))]
struct State {
    length: u64,
    words: [u64; 4],
    small: [u32; 8],
    block: [u8; 64],
    kind: i32,
    used: u32,
}

static MD5_WORDS: [u32; 64] = [
    0xd76a_a478,
    0xe8c7_b756,
    0x2420_70db,
    0xc1bd_ceee,
    0xf57c_0faf,
    0x4787_c62a,
    0xa830_4613,
    0xfd46_9501,
    0x6980_98d8,
    0x8b44_f7af,
    0xffff_5bb1,
    0x895c_d7be,
    0x6b90_1122,
    0xfd98_7193,
    0xa679_438e,
    0x49b4_0821,
    0xf61e_2562,
    0xc040_b340,
    0x265e_5a51,
    0xe9b6_c7aa,
    0xd62f_105d,
    0x0244_1453,
    0xd8a1_e681,
    0xe7d3_fbc8,
    0x21e1_cde6,
    0xc337_07d6,
    0xf4d5_0d87,
    0x455a_14ed,
    0xa9e3_e905,
    0xfcef_a3f8,
    0x676f_02d9,
    0x8d2a_4c8a,
    0xfffa_3942,
    0x8771_f681,
    0x6d9d_6122,
    0xfde5_380c,
    0xa4be_ea44,
    0x4bde_cfa9,
    0xf6bb_4b60,
    0xbebf_bc70,
    0x289b_7ec6,
    0xeaa1_27fa,
    0xd4ef_3085,
    0x0488_1d05,
    0xd9d4_d039,
    0xe6db_99e5,
    0x1fa2_7cf8,
    0xc4ac_5665,
    0xf429_2244,
    0x432a_ff97,
    0xab94_23a7,
    0xfc93_a039,
    0x655b_59c3,
    0x8f0c_cc92,
    0xffef_f47d,
    0x8584_5dd1,
    0x6fa8_7e4f,
    0xfe2c_e6e0,
    0xa301_4314,
    0x4e08_11a1,
    0xf753_7e82,
    0xbd3a_f235,
    0x2ad7_d2bb,
    0xeb86_d391,
];

static MD5_TURNS: [[u32; 4]; 4] = [[7, 12, 17, 22], [5, 9, 14, 20], [4, 11, 16, 23], [6, 10, 15, 21]];

static SHA256_WORDS: [u32; 64] = [
    0x428a_2f98,
    0x7137_4491,
    0xb5c0_fbcf,
    0xe9b5_dba5,
    0x3956_c25b,
    0x59f1_11f1,
    0x923f_82a4,
    0xab1c_5ed5,
    0xd807_aa98,
    0x1283_5b01,
    0x2431_85be,
    0x550c_7dc3,
    0x72be_5d74,
    0x80de_b1fe,
    0x9bdc_06a7,
    0xc19b_f174,
    0xe49b_69c1,
    0xefbe_4786,
    0x0fc1_9dc6,
    0x240c_a1cc,
    0x2de9_2c6f,
    0x4a74_84aa,
    0x5cb0_a9dc,
    0x76f9_88da,
    0x983e_5152,
    0xa831_c66d,
    0xb003_27c8,
    0xbf59_7fc7,
    0xc6e0_0bf3,
    0xd5a7_9147,
    0x06ca_6351,
    0x1429_2967,
    0x27b7_0a85,
    0x2e1b_2138,
    0x4d2c_6dfc,
    0x5338_0d13,
    0x650a_7354,
    0x766a_0abb,
    0x81c2_c92e,
    0x9272_2c85,
    0xa2bf_e8a1,
    0xa81a_664b,
    0xc24b_8b70,
    0xc76c_51a3,
    0xd192_e819,
    0xd699_0624,
    0xf40e_3585,
    0x106a_a070,
    0x19a4_c116,
    0x1e37_6c08,
    0x2748_774c,
    0x34b0_bcb5,
    0x391c_0cb3,
    0x4ed8_aa4a,
    0x5b9c_ca4f,
    0x682e_6ff3,
    0x748f_82ee,
    0x78a5_636f,
    0x84c8_7814,
    0x8cc7_0208,
    0x90be_fffa,
    0xa450_6ceb,
    0xbef9_a3f7,
    0xc671_78f2,
];

const PRIME1: u64 = 0x9E37_79B1_85EB_CA87;
const PRIME2: u64 = 0xC2B2_AE3D_27D4_EB4F;
const PRIME3: u64 = 0x1656_67B1_9E37_79F9;
const PRIME4: u64 = 0x85EB_CA77_C2B2_AE63;
const PRIME5: u64 = 0x27D4_EB2F_1656_67C5;

#[inline(always)]
fn md5(state: &mut [u32; 8], block: &[u8; 64]) {
    let mut words = [0u32; 16];
    for (word, bytes) in words.iter_mut().zip(block.chunks_exact(4)) {
        *word = u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
    }
    let [mut a, mut b, mut c, mut d, ..] = *state;
    macro_rules! turn {
        ($part:expr, $mix:expr, $index:expr) => {
            for i in ($part * 16..$part * 16 + 16).step_by(4) {
                let step = |first: u32, second: u32, third: u32, fourth: u32, i: usize| {
                    let mixed: u32 = $mix(second, third, fourth);
                    let sum = first.wrapping_add(mixed).wrapping_add(MD5_WORDS[i]).wrapping_add(words[$index(i) & 15]);
                    second.wrapping_add(sum.rotate_left(MD5_TURNS[$part][i & 3]))
                };
                a = step(a, b, c, d, i);
                d = step(d, a, b, c, i + 1);
                c = step(c, d, a, b, i + 2);
                b = step(b, c, d, a, i + 3);
            }
        };
    }
    turn!(0, |b: u32, c: u32, d: u32| (b & c) | (!b & d), |i: usize| i);
    turn!(1, |b: u32, c: u32, d: u32| (d & b) | (!d & c), |i: usize| 5 * i + 1);
    turn!(2, |b: u32, c: u32, d: u32| b ^ c ^ d, |i: usize| 3 * i + 5);
    turn!(3, |b: u32, c: u32, d: u32| c ^ (b | !d), |i: usize| 7 * i);
    for (place, value) in state.iter_mut().zip([a, b, c, d]) {
        *place = place.wrapping_add(value);
    }
}

#[inline(always)]
fn sha1(state: &mut [u32; 8], block: &[u8; 64]) {
    let mut words = [0u32; 80];
    for (word, bytes) in words.iter_mut().zip(block.chunks_exact(4)) {
        *word = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
    }
    for i in 16..80 {
        words[i] = (words[i - 3] ^ words[i - 8] ^ words[i - 14] ^ words[i - 16]).rotate_left(1);
    }
    let [mut a, mut b, mut c, mut d, mut e, ..] = *state;
    macro_rules! turn {
        ($part:expr, $constant:expr, $mix:expr) => {
            for i in ($part * 20..$part * 20 + 20).step_by(5) {
                let step = |first: u32, second: u32, third: u32, fourth: u32, fifth: u32, i: usize| {
                    let mixed: u32 = $mix(second, third, fourth);
                    fifth
                        .wrapping_add(first.rotate_left(5))
                        .wrapping_add(mixed)
                        .wrapping_add($constant)
                        .wrapping_add(words[i])
                };
                e = step(a, b, c, d, e, i);
                b = b.rotate_left(30);
                d = step(e, a, b, c, d, i + 1);
                a = a.rotate_left(30);
                c = step(d, e, a, b, c, i + 2);
                e = e.rotate_left(30);
                b = step(c, d, e, a, b, i + 3);
                d = d.rotate_left(30);
                a = step(b, c, d, e, a, i + 4);
                c = c.rotate_left(30);
            }
        };
    }
    turn!(0, 0x5A82_7999, |b: u32, c: u32, d: u32| (b & c) | (!b & d));
    turn!(1, 0x6ED9_EBA1, |b: u32, c: u32, d: u32| b ^ c ^ d);
    turn!(2, 0x8F1B_BCDC, |b: u32, c: u32, d: u32| (b & c) | (d & (b | c)));
    turn!(3, 0xCA62_C1D6, |b: u32, c: u32, d: u32| b ^ c ^ d);
    for (place, value) in state.iter_mut().zip([a, b, c, d, e]) {
        *place = place.wrapping_add(value);
    }
}

#[inline(always)]
fn sha256(state: &mut [u32; 8], block: &[u8; 64]) {
    let mut words = [0u32; 64];
    for (word, bytes) in words.iter_mut().zip(block.chunks_exact(4)) {
        *word = u32::from_be_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]);
    }
    for i in 16..64 {
        let first = words[i - 15].rotate_right(7) ^ words[i - 15].rotate_right(18) ^ (words[i - 15] >> 3);
        let second = words[i - 2].rotate_right(17) ^ words[i - 2].rotate_right(19) ^ (words[i - 2] >> 10);
        words[i] = words[i - 16].wrapping_add(first).wrapping_add(words[i - 7]).wrapping_add(second);
    }
    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut h] = *state;
    macro_rules! step {
        ($a:ident $b:ident $c:ident $d:ident $e:ident $f:ident $g:ident $h:ident $i:expr) => {
            let high = $e.rotate_right(6) ^ $e.rotate_right(11) ^ $e.rotate_right(25);
            let choice = $g ^ ($e & ($f ^ $g));
            let first = $h
                .wrapping_add(high)
                .wrapping_add(choice)
                .wrapping_add(SHA256_WORDS[$i])
                .wrapping_add(words[$i]);
            let low = $a.rotate_right(2) ^ $a.rotate_right(13) ^ $a.rotate_right(22);
            let most = ($a & $b) | ($c & ($a | $b));
            $d = $d.wrapping_add(first);
            $h = first.wrapping_add(low).wrapping_add(most);
        };
    }
    for i in (0..64).step_by(8) {
        step!(a b c d e f g h i);
        step!(h a b c d e f g i + 1);
        step!(g h a b c d e f i + 2);
        step!(f g h a b c d e i + 3);
        step!(e f g h a b c d i + 4);
        step!(d e f g h a b c i + 5);
        step!(c d e f g h a b i + 6);
        step!(b c d e f g h a i + 7);
    }
    for (place, value) in state.iter_mut().zip([a, b, c, d, e, f, g, h]) {
        *place = place.wrapping_add(value);
    }
}

#[inline(always)]
fn round(sum: u64, value: u64) -> u64 {
    sum.wrapping_add(value.wrapping_mul(PRIME2)).rotate_left(31).wrapping_mul(PRIME1)
}

#[inline(always)]
fn word(bytes: &[u8]) -> u64 {
    u64::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7]])
}

#[inline(always)]
fn xxh64(words: &mut [u64; 4], block: &[u8; 64]) {
    for half in block.chunks_exact(32) {
        for (sum, bytes) in words.iter_mut().zip(half.chunks_exact(8)) {
            *sum = round(*sum, word(bytes));
        }
    }
}

fast! {
    fn blocks(state: &mut State, data: &[[u8; 64]]) {
        match state.kind {
            MD5 => for block in data { md5(&mut state.small, block) },
            SHA1 => for block in data { sha1(&mut state.small, block) },
            SHA256 => for block in data { sha256(&mut state.small, block) },
            _ => for block in data { xxh64(&mut state.words, block) },
        }
    }
}

#[no_mangle]
pub extern "C" fn lime_rust_digest_size() -> i32 {
    size_of::<State>() as i32
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_digest_start(memory: *mut u8, kind: i32) {
    (memory as *mut State).write_unaligned(State {
        length: 0,
        words: [PRIME1.wrapping_add(PRIME2), PRIME2, 0, 0u64.wrapping_sub(PRIME1)],
        small: match kind {
            SHA256 => [
                0x6a09_e667,
                0xbb67_ae85,
                0x3c6e_f372,
                0xa54f_f53a,
                0x510e_527f,
                0x9b05_688c,
                0x1f83_d9ab,
                0x5be0_cd19,
            ],
            _ => [0x6745_2301, 0xEFCD_AB89, 0x98BA_DCFE, 0x1032_5476, 0xC3D2_E1F0, 0, 0, 0],
        },
        block: [0; 64],
        kind,
        used: 0,
    });
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_digest_update(memory: *mut u8, data: *const u8, length: i32) {
    if data.is_null() || length <= 0 {
        return;
    }
    let mut state = (memory as *const State).read_unaligned();
    state.update(core::slice::from_raw_parts(data, length as usize));
    (memory as *mut State).write_unaligned(state);
}

impl State {
    unsafe fn update(&mut self, mut data: &[u8]) {
        let state = self;
        state.length = state.length.wrapping_add(data.len() as u64);
        if state.used > 0 {
            let used = state.used as usize;
            let count = data.len().min(64 - used);
            state.block[used..used + count].copy_from_slice(&data[..count]);
            state.used += count as u32;
            data = &data[count..];
            if state.used < 64 {
                return;
            }
            let block = [state.block];
            blocks(state, &block);
            state.used = 0;
        }
        let count = data.len() / 64;
        blocks(state, core::slice::from_raw_parts(data.as_ptr() as *const [u8; 64], count));
        let rest = &data[count * 64..];
        state.block[..rest.len()].copy_from_slice(rest);
        state.used = rest.len() as u32;
    }
}

fn finish_xxh64(state: &State) -> u64 {
    let used = state.used as usize;
    let mut rest = &state.block[..used];
    let mut words = state.words;
    if rest.len() >= 32 {
        for (sum, bytes) in words.iter_mut().zip(rest.chunks_exact(8)) {
            *sum = round(*sum, word(bytes));
        }
        rest = &rest[32..];
    }
    let mut hash = if state.length >= 32 {
        let mut hash = words[0]
            .rotate_left(1)
            .wrapping_add(words[1].rotate_left(7))
            .wrapping_add(words[2].rotate_left(12))
            .wrapping_add(words[3].rotate_left(18));
        for value in words {
            hash = (hash ^ round(0, value)).wrapping_mul(PRIME1).wrapping_add(PRIME4);
        }
        hash
    } else {
        PRIME5
    };
    hash = hash.wrapping_add(state.length);
    while rest.len() >= 8 {
        hash = (hash ^ round(0, word(rest))).rotate_left(27).wrapping_mul(PRIME1).wrapping_add(PRIME4);
        rest = &rest[8..];
    }
    if rest.len() >= 4 {
        let value = u32::from_le_bytes([rest[0], rest[1], rest[2], rest[3]]) as u64;
        hash = (hash ^ value.wrapping_mul(PRIME1)).rotate_left(23).wrapping_mul(PRIME2).wrapping_add(PRIME3);
        rest = &rest[4..];
    }
    for value in rest {
        hash = (hash ^ (*value as u64).wrapping_mul(PRIME5)).rotate_left(11).wrapping_mul(PRIME1);
    }
    hash ^= hash >> 33;
    hash = hash.wrapping_mul(PRIME2);
    hash ^= hash >> 29;
    hash = hash.wrapping_mul(PRIME3);
    hash ^ (hash >> 32)
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_digest_finish(memory: *mut u8, result: *mut u8) -> i32 {
    let mut state = (memory as *const State).read_unaligned();
    if state.kind == XXH64 {
        let hash = finish_xxh64(&state).to_be_bytes();
        core::ptr::copy_nonoverlapping(hash.as_ptr(), result, 8);
        return 8;
    }
    let bits = state.length.wrapping_mul(8);
    let used = state.used as usize;
    let mut last = [[0u8; 64]; 2];
    last[0][..used].copy_from_slice(&state.block[..used]);
    last[0][used] = 0x80;
    let count = if used < 56 { 1 } else { 2 };
    let ending = if state.kind == MD5 { bits.to_le_bytes() } else { bits.to_be_bytes() };
    last[count - 1][56..].copy_from_slice(&ending);
    blocks(&mut state, &last[..count]);
    let words = match state.kind {
        MD5 => 4,
        SHA1 => 5,
        _ => 8,
    };
    for (i, value) in state.small[..words].iter().enumerate() {
        let bytes = if state.kind == MD5 { value.to_le_bytes() } else { value.to_be_bytes() };
        core::ptr::copy_nonoverlapping(bytes.as_ptr(), result.add(i * 4), 4);
    }
    words as i32 * 4
}

const fn tables() -> [[u32; 256]; 16] {
    let mut table = [[0; 256]; 16];
    let mut i = 0;
    while i < 256 {
        let mut value = i as u32;
        let mut bit = 0;
        while bit < 8 {
            value = if value & 1 != 0 { 0xEDB8_8320 ^ (value >> 1) } else { value >> 1 };
            bit += 1;
        }
        table[0][i] = value;
        i += 1;
    }
    let mut row = 1;
    while row < 16 {
        let mut i = 0;
        while i < 256 {
            let value = table[row - 1][i];
            table[row][i] = table[0][(value & 0xFF) as usize] ^ (value >> 8);
            i += 1;
        }
        row += 1;
    }
    table
}

static CRC: [[u32; 256]; 16] = tables();

fn crc32(seed: u32, data: &[u8]) -> u32 {
    let mut crc = !seed;
    let whole = data.chunks_exact(16);
    let rest = whole.remainder();
    for bytes in whole {
        let start = crc.to_le_bytes();
        let mut next = 0;
        for i in 0..16 {
            let value = if i < 4 { bytes[i] ^ start[i] } else { bytes[i] };
            next ^= CRC[15 - i][value as usize];
        }
        crc = next;
    }
    for value in rest {
        crc = CRC[0][((crc ^ *value as u32) & 0xFF) as usize] ^ (crc >> 8);
    }
    !crc
}

fn adler32(data: &[u8]) -> u32 {
    let (mut a, mut b) = (1u32, 0u32);
    for part in data.chunks(5552) {
        for value in part {
            a += *value as u32;
            b += a;
        }
        a %= 65521;
        b %= 65521;
    }
    (b << 16) | a
}

fn fnv1a(data: &[u8]) -> u32 {
    data.iter().fold(0x811C_9DC5, |hash, value| (hash ^ *value as u32).wrapping_mul(0x0100_0193))
}

fn murmur3(seed: u32, data: &[u8]) -> u32 {
    let mix = |value: u32| value.wrapping_mul(0xCC9E_2D51).rotate_left(15).wrapping_mul(0x1B87_3593);
    let mut hash = seed;
    let whole = data.chunks_exact(4);
    let rest = whole.remainder();
    for bytes in whole {
        hash ^= mix(u32::from_le_bytes([bytes[0], bytes[1], bytes[2], bytes[3]]));
        hash = hash.rotate_left(13).wrapping_mul(5).wrapping_add(0xE654_6B64);
    }
    if !rest.is_empty() {
        let value = rest.iter().rev().fold(0u32, |value, byte| (value << 8) | *byte as u32);
        hash ^= mix(value);
    }
    hash ^= data.len() as u32;
    hash = (hash ^ (hash >> 16)).wrapping_mul(0x85EB_CA6B);
    hash = (hash ^ (hash >> 13)).wrapping_mul(0xC2B2_AE35);
    hash ^ (hash >> 16)
}

#[no_mangle]
pub unsafe extern "C" fn lime_rust_hash(kind: i32, data: *const u8, length: i32, seed: i32) -> i32 {
    let data = if data.is_null() || length <= 0 {
        &[][..]
    } else {
        core::slice::from_raw_parts(data, length as usize)
    };
    (match kind {
        0 => crc32(seed as u32, data),
        1 => adler32(data),
        2 => fnv1a(data),
        _ => murmur3(seed as u32, data),
    }) as i32
}
