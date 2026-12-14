namespace win32;

// Audited Win32 C-ABI trampolines for user32.dll and kernel32.dll.
extern ptr fn win_u32_0(fp: u64) -> u32;
extern ptr fn win_u32_1(fp: u64, a: u64) -> u32;
extern ptr fn win_i32_0(fp: u64) -> i32;
extern ptr fn win_i32_1(fp: u64, a: u64) -> i32;
extern ptr fn win_i32_2(fp: u64, a: u64, b: u64) -> i32;
extern ptr fn win_i32_4(fp: u64, a: u64, b: u64, c: u64, d: u64) -> i32;
extern ptr fn win_i32_6(fp: u64, a: u64, b: u64, c: u64, d: u64, e: u64, f: u64) -> i32;
extern ptr fn win_u64_0(fp: u64) -> u64;
extern ptr fn win_u64_1(fp: u64, a: u64) -> u64;
extern ptr fn win_u64_2(fp: u64, a: u64, b: u64) -> u64;
