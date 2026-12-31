use core::ops::{Deref, DerefMut};

extern "C" {
    fn calloc(count: usize, size: usize) -> *mut u8;
    fn free(memory: *mut u8);
}

pub struct Memory<T: Copy> {
    data: *mut T,
    length: usize,
}

impl<T: Copy> Memory<T> {
    pub fn new(length: usize) -> Option<Self> {
        let size = core::mem::size_of::<T>();
        let data = unsafe { calloc(length.max(1), size) } as *mut T;
        if data.is_null() {
            return None;
        }
        Some(Self { data, length })
    }
}

unsafe impl<T: Copy + Send> Send for Memory<T> {}
unsafe impl<T: Copy + Sync> Sync for Memory<T> {}

impl<T: Copy> Deref for Memory<T> {
    type Target = [T];

    #[inline(always)]
    fn deref(&self) -> &[T] {
        unsafe { core::slice::from_raw_parts(self.data, self.length) }
    }
}

impl<T: Copy> DerefMut for Memory<T> {
    #[inline(always)]
    fn deref_mut(&mut self) -> &mut [T] {
        unsafe { core::slice::from_raw_parts_mut(self.data, self.length) }
    }
}

impl<T: Copy> Drop for Memory<T> {
    fn drop(&mut self) {
        unsafe { free(self.data as *mut u8) }
    }
}

type Job = unsafe extern "C" fn(context: *mut core::ffi::c_void, index: i32);

extern "C" {
    fn lime_parallel(jobs: i32, job: Job, context: *mut core::ffi::c_void);
    fn lime_parallel_jobs(pixels: usize) -> i32;
}

pub fn parallel<F: Fn(usize, usize) + Sync>(rows: usize, pixels: usize, work: F) {
    struct Context<'a, F> {
        work: &'a F,
        rows: usize,
        jobs: usize,
    }

    unsafe extern "C" fn run<F: Fn(usize, usize) + Sync>(context: *mut core::ffi::c_void, index: i32) {
        let context = &*(context as *const Context<F>);
        let index = index as usize;
        let first = context.rows * index / context.jobs;
        let last = context.rows * (index + 1) / context.jobs;
        if last > first {
            (context.work)(first, last);
        }
    }

    let jobs = unsafe { lime_parallel_jobs(pixels) }.max(1) as usize;
    let jobs = jobs.min(rows.max(1));
    if jobs == 1 {
        work(0, rows);
        return;
    }
    let mut context = Context { work: &work, rows, jobs };
    unsafe { lime_parallel(jobs as i32, run::<F>, &mut context as *mut Context<F> as *mut core::ffi::c_void) };
}

#[derive(Clone, Copy)]
pub struct Shared<T>(pub *mut T);

unsafe impl<T> Send for Shared<T> {}
unsafe impl<T> Sync for Shared<T> {}

impl<T> Shared<T> {
    #[inline(always)]
    pub unsafe fn slice<'a>(&self, offset: usize, length: usize) -> &'a mut [T] {
        core::slice::from_raw_parts_mut(self.0.add(offset), length)
    }
}
