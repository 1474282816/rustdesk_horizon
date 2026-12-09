// 验证："隐藏系统光标 + DXGI 采集" 能否同时拿到高帧率和干净画面。
// 做法：把系统光标换成 1x1 全透明光标 -> DXGI 抓帧 -> 检查画面中心有没有光标 -> 恢复。
// 用法（管理员）：cargo run --example cursor_hide_probe --release -- 1280 720
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use scrap::{Capturer, Display, TraitCapturer, TraitPixelBuffer};
    use std::time::Duration;
    use winapi::um::wingdi::{
        CreateBitmap, DeleteObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB, DIB_RGB_COLORS,
    };
    use winapi::um::winuser::{
        CreateIconIndirect, DestroyCursor, SetSystemCursor, SystemParametersInfoW, ICONINFO,
        SPI_SETCURSORS,
    };

    // OCR_* 常量 winapi 没导出，按 Windows 头文件定义直接写值
    const OCR_NORMAL: u32 = 32512;
    const OCR_IBEAM: u32 = 32513;
    const OCR_WAIT: u32 = 32514;
    const OCR_CROSS: u32 = 32515;
    const OCR_UP: u32 = 32516;
    const OCR_SIZENWSE: u32 = 32642;
    const OCR_SIZENESW: u32 = 32643;
    const OCR_SIZEWE: u32 = 32644;
    const OCR_SIZENS: u32 = 32645;
    const OCR_SIZEALL: u32 = 32646;
    const OCR_NO: u32 = 32648;
    const OCR_HAND: u32 = 32649;
    const OCR_APPSTARTING: u32 = 32650;
    const OCR_HELP: u32 = 32651;

    const CURSOR_IDS: [u32; 14] = [
        OCR_NORMAL, OCR_IBEAM, OCR_WAIT, OCR_CROSS, OCR_UP, OCR_SIZENWSE, OCR_SIZENESW,
        OCR_SIZEWE, OCR_SIZENS, OCR_SIZEALL, OCR_NO, OCR_HAND, OCR_APPSTARTING, OCR_HELP,
    ];

    /// 把系统光标换成全透明；返回 false 表示失败
    unsafe fn hide_system_cursor() -> bool {
        // 32bpp 颜色位图 1x1 全 0
        let mut bmi: BITMAPINFO = std::mem::zeroed();
        bmi.bmiHeader.biSize = std::mem::size_of::<BITMAPINFOHEADER>() as _;
        bmi.bmiHeader.biWidth = 1;
        bmi.bmiHeader.biHeight = 1;
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;
        let color = CreateBitmap(1, 1, 1, 32, std::ptr::null());
        // AND mask 全 1 = 完全透明（像素保持原样）
        let mask_bits = [0xFFu8; 4];
        let mask = CreateBitmap(1, 1, 1, 1, mask_bits.as_ptr() as _);
        if color.is_null() || mask.is_null() {
            if !color.is_null() {
                DeleteObject(color as _);
            }
            if !mask.is_null() {
                DeleteObject(mask as _);
            }
            return false;
        }
        let mut ii: ICONINFO = std::mem::zeroed();
        ii.fIcon = 0; // 0 = cursor
        ii.xHotspot = 0;
        ii.yHotspot = 0;
        ii.hbmMask = mask;
        ii.hbmColor = color;
        let hcur = CreateIconIndirect(&mut ii);
        DeleteObject(color as _);
        DeleteObject(mask as _);
        if hcur.is_null() {
            return false;
        }
        let mut ok = true;
        for id in CURSOR_IDS {
            // SetSystemCursor 会接管句柄所有权，每个 id 需要独立副本
            let copy = winapi::um::winuser::CopyIcon(hcur);
            if copy.is_null() || SetSystemCursor(copy, id) == 0 {
                ok = false;
            }
        }
        DestroyCursor(hcur);
        ok
    }

    unsafe fn restore_system_cursor() {
        // 从注册表重载光标方案
        SystemParametersInfoW(SPI_SETCURSORS, 0, std::ptr::null_mut(), 0);
    }

    fn grab_dxgi(display_name: &str) -> Option<(Vec<u8>, usize, usize)> {
        let displays = Display::all().unwrap_or_default();
        let d = displays.into_iter().find(|d| d.name() == display_name)?;
        let mut c = Capturer::new(d).ok()?;
        if c.is_gdi() {
            println!("  WARNING: fell back to GDI");
        }
        for _ in 0..20 {
            if let Ok(f) = c.frame(Duration::from_millis(300)) {
                if let scrap::Frame::PixelBuffer(pb) = f {
                    let w = pb.width();
                    let h = pb.height();
                    let mut rgba = Vec::new();
                    if scrap::convert(&pb, scrap::Pixfmt::RGBA, &mut rgba).is_ok() {
                        return Some((rgba, w, h));
                    }
                }
            }
        }
        None
    }

    /// 在中心 200x200 里找"纯白像素密集块"（光标箭头特征）
    fn find_cursor_like(data: &[u8], w: usize, h: usize) -> usize {
        let (cx0, cy0) = (w / 2 - 100, h / 2 - 100);
        let mut best = 0usize;
        for by in (0..200).step_by(4) {
            for bx in (0..200).step_by(4) {
                let mut white = 0;
                for yy in (0..32).step_by(2) {
                    for xx in (0..32).step_by(2) {
                        let x = cx0 + bx + xx;
                        let y = cy0 + by + yy;
                        if x >= w || y >= h {
                            continue;
                        }
                        let i = (y * w + x) * 4;
                        if i + 2 < data.len()
                            && data[i] > 240
                            && data[i + 1] > 240
                            && data[i + 2] > 240
                        {
                            white += 1;
                        }
                    }
                }
                if white > best {
                    best = white;
                }
            }
        }
        best
    }

    pub fn run() {
        let w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(1280);
        let h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(720);

        let modes = vec![virtual_display_manager::MonitorMode { width: w, height: h, sync: 60 }];
        if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
            println!("[plug_in] FAIL {e}");
            return;
        }
        let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
        if name.is_empty() {
            return;
        }
        println!("[vd] '{name}'");
        std::thread::sleep(Duration::from_millis(1500));

        // 把鼠标移到虚拟屏中心
        let (pw, ph, ox, oy) = physical(&name).unwrap_or((w as usize, h as usize, 0, 0));
        unsafe {
            winapi::um::winuser::SetCursorPos(ox + pw as i32 / 2, oy + ph as i32 / 2);
        }
        std::thread::sleep(Duration::from_millis(600));

        // --- 基准：不隐藏光标 ---
        if let Some((d, fw, fh)) = grab_dxgi(&name) {
            println!("[before] 光标本底(白像素簇) = {}", find_cursor_like(&d, fw, fh));
        }

        // --- 隐藏系统光标后再抓 ---
        let hid = unsafe { hide_system_cursor() };
        println!("[hide] SetSystemCursor => {}", hid);
        std::thread::sleep(Duration::from_millis(600));
        let after = grab_dxgi(&name).map(|(d, fw, fh)| find_cursor_like(&d, fw, fh));
        println!("[after ] 光标本底(白像素簇) = {:?}", after);

        unsafe { restore_system_cursor() };
        println!("[restore] done");

        let _ = virtual_display_manager::plug_out_monitor(1, false, true);
    }

    fn physical(name: &str) -> Option<(usize, usize, i32, i32)> {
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
        let pos = unsafe { dm.u1.s2() };
        Some((
            dm.dmPelsWidth as usize,
            dm.dmPelsHeight as usize,
            pos.dmPosition.x,
            pos.dmPosition.y,
        ))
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
