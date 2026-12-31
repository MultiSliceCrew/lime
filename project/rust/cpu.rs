#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
mod detect {
    #[cfg(target_arch = "x86")]
    use core::arch::x86::{__cpuid, __cpuid_count, _xgetbv};
    #[cfg(target_arch = "x86_64")]
    use core::arch::x86_64::{__cpuid, __cpuid_count, _xgetbv};
    use core::sync::atomic::{AtomicU8, Ordering};

    static STATE: AtomicU8 = AtomicU8::new(0);

    #[target_feature(enable = "xsave")]
    unsafe fn saved_registers() -> u64 {
        _xgetbv(0)
    }

    #[allow(unused_unsafe)]
    unsafe fn read() -> bool {
        if __cpuid(0).eax < 7 {
            return false;
        }
        let first = __cpuid(1).ecx;
        let needed = (1 << 12) | (1 << 27) | (1 << 28);
        if first & needed != needed || saved_registers() & 6 != 6 {
            return false;
        }
        let second = __cpuid_count(7, 0).ebx;
        second & (1 << 5) != 0 && second & (1 << 8) != 0
    }

    pub fn wide() -> bool {
        match STATE.load(Ordering::Relaxed) {
            0 => {
                let found = unsafe { read() };
                STATE.store(if found { 2 } else { 1 }, Ordering::Relaxed);
                found
            }
            state => state == 2,
        }
    }
}

#[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
pub use detect::wide;

#[cfg(not(any(target_arch = "x86", target_arch = "x86_64")))]
pub fn wide() -> bool {
    false
}

macro_rules! fast {
    ($(#[$meta:meta])* $vis:vis fn $name:ident($($arg:ident: $kind:ty),* $(,)?) $(-> $result:ty)? $body:block) => {
        $(#[$meta])*
        $vis unsafe fn $name($($arg: $kind),*) $(-> $result)? {
            #[inline(always)]
            unsafe fn plain($($arg: $kind),*) $(-> $result)? $body

            #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
            {
                #[target_feature(enable = "avx2,fma,bmi1,bmi2,popcnt,lzcnt")]
                unsafe fn wide($($arg: $kind),*) $(-> $result)? {
                    plain($($arg),*)
                }

                if $crate::cpu::wide() {
                    return wide($($arg),*);
                }
            }

            plain($($arg),*)
        }
    };
}
