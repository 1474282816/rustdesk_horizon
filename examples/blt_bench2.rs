// 对比两种 GDI 采集路径的耗时：
//   A. CreateCompatibleBitmap + BitBlt + GetDIBits（scrap 现在的做法）
//   B. CreateDIBSection 直接映射内存 + BitBlt（省掉 GetDIBits 的整块拷贝）
// 用法（管理员）：cargo run --example blt_bench2 --release -- 3120 2080 100
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use std::mem::size_of;
    use std::time::{Duration, Instant};
    use winapi::um::wingdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, CreateDCW, CreateDIBSection,
        DeleteDC, DeleteObject, GetDIBits, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB,
        DIB_RGB_COLORS, SRCCOPY,
    };

    pub fn run() {
        // phys 模式下前三个参数不是数字，需要单独取
        let a1 = std::env::args().nth(1).unwrap_or_default();
        let physical_only = a1 == "phys";
        let req_w: u32 = if physical_only { 0 } else { a1.parse().unwrap_or(3120) };
        let req_h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(2080);
        let frames: u32 = std::env::args().nth(3).and_then(|s| s.parse().ok()).unwrap_or(100);

        // 传 "phys" 时测物理屏（用当前活动的第一块屏），否则插虚拟屏
        let name = if physical_only {
            use winapi::um::wingdi::{
                DISPLAY_DEVICEW, DISPLAY_DEVICE_ACTIVE, DISPLAY_DEVICE_MIRRORING_DRIVER,
            };
            use winapi::um::winuser::EnumDisplayDevicesW;
            let mut found = String::new();
            unsafe {
                let mut i = 0u32;
                loop {
                    let mut dd: DISPLAY_DEVICEW = std::mem::zeroed();
                    dd.cb = std::mem::size_of::<DISPLAY_DEVICEW>() as u32;
                    if EnumDisplayDevicesW(std::ptr::null(), i, &mut dd, 0) == 0 {
                        break;
                    }
                    i += 1;
                    if dd.StateFlags & DISPLAY_DEVICE_ACTIVE == 0
                        || dd.StateFlags & DISPLAY_DEVICE_MIRRORING_DRIVER > 0
                    {
                        continue;
                    }
                    let len = dd.DeviceName.iter().position(|&c| c == 0).unwrap_or(32);
                    found = String::from_utf16_lossy(&dd.DeviceName[..len]);
                    break;
                }
            }
            found
        } else {
            let modes = vec![virtual_display_manager::MonitorMode {
                width: req_w,
                height: req_h,
                sync: 60,
            }];
            if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
                println!("[plug_in] FAIL {e}");
                return;
            }
            virtual_display_manager::get_virtual_display_name(1).unwrap_or_default()
        };
        if name.is_empty() {
            println!("no display name");
            return;
        }
        std::thread::sleep(Duration::from_millis(1200));
        let (w, h) = physical_size(&name).unwrap_or((req_w as usize, req_h as usize));
        println!("[vd] '{name}' {w}x{h}  ({:.2} Mpx)", (w * h) as f64 / 1e6);

        let wide: Vec<u16> = name.encode_utf16().chain(Some(0)).collect();
        unsafe {
            let screen_dc = CreateDCW(wide.as_ptr(), std::ptr::null(), std::ptr::null(), std::ptr::null());
            if screen_dc.is_null() {
                println!("CreateDCW failed");
                return;
            }
            let row = w * 4;

            // ---------- 路径 A：CompatibleBitmap + GetDIBits ----------
            {
                let dc = CreateCompatibleDC(screen_dc);
                let bmp = CreateCompatibleBitmap(screen_dc, w as i32, h as i32);
                SelectObject(dc, bmp as _);
                let mut bmi: BITMAPINFO = std::mem::zeroed();
                bmi.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as _;
                bmi.bmiHeader.biWidth = w as i32;
                bmi.bmiHeader.biHeight = -(h as i32);
                bmi.bmiHeader.biPlanes = 1;
                bmi.bmiHeader.biBitCount = 32;
                bmi.bmiHeader.biCompression = BI_RGB;
                bmi.bmiHeader.biSizeImage = row as u32 * h as u32;
                let mut data = vec![0u8; row * h];
                for _ in 0..5 {
                    BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
                }
                let mut blt = Duration::ZERO;
                let mut dib = Duration::ZERO;
                for _ in 0..frames {
                    let t = Instant::now();
                    BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
                    blt += t.elapsed();
                    let t2 = Instant::now();
                    GetDIBits(dc, bmp, 0, h as u32, data.as_mut_ptr() as _, &mut bmi, DIB_RGB_COLORS);
                    dib += t2.elapsed();
                }
                DeleteObject(bmp as _);
                DeleteDC(dc);
                let b = blt.as_secs_f64() * 1000.0 / frames as f64;
                let d = dib.as_secs_f64() * 1000.0 / frames as f64;
                println!("[A] CompatibleBitmap+GetDIBits: BitBlt={b:.2}ms GetDIBits={d:.2}ms 合计={:.2}ms -> {:.1} fps", b + d, 1000.0 / (b + d));
            }

            // ---------- 路径 B：DIBSection 直接映射 ----------
            {
                let mut bmi: BITMAPINFO = std::mem::zeroed();
                bmi.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as _;
                bmi.bmiHeader.biWidth = w as i32;
                bmi.bmiHeader.biHeight = -(h as i32);
                bmi.bmiHeader.biPlanes = 1;
                bmi.bmiHeader.biBitCount = 32;
                bmi.bmiHeader.biCompression = BI_RGB;
                bmi.bmiHeader.biSizeImage = row as u32 * h as u32;
                let mut bits: *mut winapi::ctypes::c_void = std::ptr::null_mut();
                let dib = CreateDIBSection(
                    screen_dc,
                    &bmi,
                    DIB_RGB_COLORS,
                    &mut bits,
                    std::ptr::null_mut(),
                    0,
                );
                if dib.is_null() || bits.is_null() {
                    println!("[B] CreateDIBSection failed");
                } else {
                    let dc = CreateCompatibleDC(screen_dc);
                    SelectObject(dc, dib as _);
                    for _ in 0..5 {
                        BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
                    }
                    let mut blt = Duration::ZERO;
                    for _ in 0..frames {
                        let t = Instant::now();
                        BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
                        blt += t.elapsed();
                    }
                    DeleteDC(dc);
                    DeleteObject(dib as _);
                    let b = blt.as_secs_f64() * 1000.0 / frames as f64;
                    println!("[B] DIBSection 直接映射: BitBlt={b:.2}ms（无额外拷贝） -> {:.1} fps", 1000.0 / b);
                }
            }

            DeleteDC(screen_dc);
        }

        if !physical_only {
            let _ = virtual_display_manager::plug_out_monitor(1, false, true);
        }
    }

    fn physical_size(name: &str) -> Option<(usize, usize)> {
        use winapi::um::wingdi::DEVMODEW;
        use winapi::um::winuser::{EnumDisplaySettingsExW, ENUM_CURRENT_SETTINGS};
        let mut wide: Vec<u16> = name.encode_utf16().chain(Some(0)).collect();
        if wide.len() < 32 {
            wide.resize(32, 0);
        }
        let mut dm: DEVMODEW = unsafe { std::mem::zeroed() };
        dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
        if unsafe { EnumDisplaySettingsExW(wide.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm, 0) } == 0 {
            return None;
        }
        Some((dm.dmPelsWidth as usize, dm.dmPelsHeight as usize))
    }
}

#[cfg(windows)]
fn main() {
    imp::run()
}

#[cfg(not(windows))]
fn main() {
    println!("windows only");
}
