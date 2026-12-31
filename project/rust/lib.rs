#![no_std]
#![allow(clippy::too_many_arguments, clippy::missing_safety_doc)]

#[macro_use]
mod cpu;
mod base64;
mod blur;
mod hash;
mod limiter;
mod memory;
mod ops;
mod pixels;
mod resample;
mod resize;
mod stats;

#[panic_handler]
fn panic(_: &core::panic::PanicInfo) -> ! {
    extern "C" {
        fn abort() -> !;
    }
    unsafe { abort() }
}

#[no_mangle]
pub extern "C" fn lime_rust_features() -> i32 {
    1 | if cpu::wide() { 2 } else { 0 }
}
