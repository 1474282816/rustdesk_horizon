// 直接测裸 BitBlt + GetDIBits 的耗时，绕开 scrap 的超时和去重逻辑。
// 这才是"采集端一帧的真实成本"。
// 用法（管理员）：cargo run --example blt_bench --release -- 3120 2080 100
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use std::mem::size_of;
    use std::time::{Duration, Instant};
    use winapi::um::wingdi::{
        BitBlt, CreateCompatibleBitmap, CreateCompatibleDC, CreateDCW, DeleteDC, DeleteObject,
        GetDIBits, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, DIB_RGB_COLORS, SRCCOPY,
    };

    pub fn run() {
        let req_w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(3120);
        let req_h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(2080);
        let frames: u32 = std::env::args().nth(3).and_then(|s| s.parse().ok()).unwrap_or(100);

        let modes = vec![virtual_display_manager::MonitorMode {
            width: req_w,
            height: req_h,
            sync: 60,
        }];
        if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
            println!("[plug_in] FAIL {e}");
            return;
        }
        let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
        if name.is_empty() {
            println!("no display name");
            return;
        }
        std::thread::sleep(Duration::from_millis(1200));

        // 取物理像素尺寸
        let (w, h) = physical_size(&name).unwrap_or((req_w as usize, req_h as usize));
        println!("[vd] '{name}' {w}x{h}");

        let wide: Vec<u16> = name.encode_utf16().chain(Some(0)).collect();
        let mut data: Vec<u8> = Vec::new();
        unsafe {
            let screen_dc = CreateDCW(wide.as_ptr(), std::ptr::null(), std::ptr::null(), std::ptr::null());
            if screen_dc.is_null() {
                println!("CreateDCW failed");
                return;
            }
            let dc = CreateCompatibleDC(screen_dc);
            let bmp = CreateCompatibleBitmap(screen_dc, w as i32, h as i32);
            SelectObject(dc, bmp as _);

            let row = w * 4;
            let mut bmi: BITMAPINFO = std::mem::zeroed();
            bmi.bmiHeader.biSize = size_of::<BITMAPINFOHEADER>() as _;
            bmi.bmiHeader.biWidth = w as i32;
            bmi.bmiHeader.biHeight = -(h as i32);
            bmi.bmiHeader.biPlanes = 1;
            bmi.bmiHeader.biBitCount = 32;
            bmi.bmiHeader.biCompression = BI_RGB;
            bmi.bmiHeader.biSizeImage = row as u32 * h as u32;

            // 预热
            for _ in 0..5 {
                BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
            }

            let mut blt_total = Duration::ZERO;
            let mut dib_total = Duration::ZERO;
            for _ in 0..frames {
                let t = Instant::now();
                let ok = BitBlt(dc, 0, 0, w as i32, h as i32, screen_dc, 0, 0, SRCCOPY);
                blt_total += t.elapsed();
                if ok == 0 {
                    println!("BitBlt failed");
                    break;
                }
                data.resize(row * h, 0);
                let t2 = Instant::now();
                GetDIBits(
                    dc,
                    bmp,
                    0,
                    h as u32,
                    data.as_mut_ptr() as _,
                    &mut bmi,
                    DIB_RGB_COLORS,
                );
                dib_total += t2.elapsed();
            }

            DeleteObject(bmp as _);
            DeleteDC(dc);
            DeleteDC(screen_dc);

            let blt_ms = blt_total.as_secs_f64() * 1000.0 / frames as f64;
            let dib_ms = dib_total.as_secs_f64() * 1000.0 / frames as f64;
            let total_ms = blt_ms + dib_ms;
            println!("[{w}x{h}] BitBlt={blt_ms:.2}ms  GetDIBits={dib_ms:.2}ms  合计={total_ms:.2}ms");
            println!(
                "  -> 纯采集上限 {:.1} fps",
                if total_ms > 0.0 { 1000.0 / total_ms } else { 0.0 }
            );
        }

        let _ = virtual_display_manager::plug_out_monitor(1, false, true);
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
