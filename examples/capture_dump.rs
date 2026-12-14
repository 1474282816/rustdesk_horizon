// 抓一帧存成 BMP，用来确认虚拟屏画面里有没有"烧进去"的鼠标光标。
// 用法（管理员）：cargo run --example capture_dump --release -- 3120 2080 dxgi out.bmp
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use scrap::{Capturer, Display, TraitCapturer, TraitPixelBuffer};
    use std::io::Write;
    use std::time::Duration;

    /// 取显示器的物理像素尺寸和桌面原点（EnumDisplaySettingsExW 的 dmPelsWidth/Height 是物理像素）
    fn physical_size(name: &str) -> Option<(usize, usize, i32, i32)> {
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

    /// 写 32 位 BGRA 的 BMP（top-down）
    fn write_bmp(path: &str, data: &[u8], w: usize, h: usize) -> std::io::Result<()> {
        let row = w * 4;
        let img_size = row * h;
        let file_size = 54 + img_size;
        let mut f = std::fs::File::create(path)?;
        let mut hdr = Vec::with_capacity(54);
        hdr.extend_from_slice(b"BM");
        hdr.extend_from_slice(&(file_size as u32).to_le_bytes());
        hdr.extend_from_slice(&0u32.to_le_bytes());
        hdr.extend_from_slice(&54u32.to_le_bytes());
        hdr.extend_from_slice(&40u32.to_le_bytes());
        hdr.extend_from_slice(&(w as i32).to_le_bytes());
        // 负高度 = top-down，和采集数据方向一致
        hdr.extend_from_slice(&(-(h as i32)).to_le_bytes());
        hdr.extend_from_slice(&1u16.to_le_bytes());
        hdr.extend_from_slice(&32u16.to_le_bytes());
        hdr.extend_from_slice(&0u32.to_le_bytes()); // BI_RGB
        hdr.extend_from_slice(&(img_size as u32).to_le_bytes());
        hdr.extend_from_slice(&2835i32.to_le_bytes());
        hdr.extend_from_slice(&2835i32.to_le_bytes());
        hdr.extend_from_slice(&0u32.to_le_bytes());
        hdr.extend_from_slice(&0u32.to_le_bytes());
        f.write_all(&hdr)?;
        // data 已经按 RGBA 紧密排列（调用方用 scrap::convert 转过）
        let need = row * h;
        f.write_all(&data[..need.min(data.len())])?;
        Ok(())
    }

    pub fn run() {
        let args: Vec<String> = std::env::args().collect();
        let req_w: u32 = args.get(1).and_then(|s| s.parse().ok()).unwrap_or(3120);
        let req_h: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(2080);
        let mode = args.get(3).cloned().unwrap_or_else(|| "dxgi".into());
        let out = args.get(4).cloned().unwrap_or_else(|| "frame.bmp".into());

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
        println!("[vd] '{name}'");
        if name.is_empty() {
            return;
        }
        // 给桌面一点时间把内容画出来
        std::thread::sleep(Duration::from_millis(2000));

        // 物理像素尺寸 + 屏幕原点（Display::width() 给的是逻辑像素，DPI 缩放会差一圈）
        let (phys_w, phys_h, origin_x, origin_y) = physical_size(&name).unwrap_or((
            req_w as usize,
            req_h as usize,
            0,
            0,
        ));
        println!("[phys] {phys_w}x{phys_h} origin=({origin_x},{origin_y})");

        // 把鼠标移到虚拟屏中心：这样光标一定在画面里
        unsafe {
            winapi::um::winuser::SetCursorPos(
                origin_x + phys_w as i32 / 2,
                origin_y + phys_h as i32 / 2,
            );
        }
        println!("[cursor] moved to virtual screen center");
        std::thread::sleep(Duration::from_millis(800));

        let w = phys_w as u32;
        let h = phys_h as u32;

        let displays = Display::all().unwrap_or_default();
        let Some(display) = displays.into_iter().find(|d| d.name() == name) else {
            println!("display not found");
            return;
        };
        let mut c = match Capturer::new(display) {
            Ok(c) => c,
            Err(e) => {
                println!("create capturer failed: {e}");
                return;
            }
        };
        if mode == "gdi" {
            c.set_gdi();
            c.cancel_captureblt();
        }
        println!("[mode] gdi={}", c.is_gdi());

        let mut last: Option<Vec<u8>> = None;
        for i in 0..40 {
            match c.frame(Duration::from_millis(500)) {
                Ok(f) => match f {
                    scrap::Frame::PixelBuffer(pb) => {
                        // 直接拿原始 BGRA + 真实 stride，避免任何转换引入的错位
                        let stride = pb.stride().get(0).copied().unwrap_or(w as usize * 4);
                        let data = pb.data();
                        let mut bgra = Vec::with_capacity(w as usize * h as usize * 4);
                        for y in 0..h as usize {
                            let start = y * stride;
                            if start + (w as usize) * 4 > data.len() {
                                break;
                            }
                            bgra.extend_from_slice(&data[start..start + (w as usize) * 4]);
                        }
                        println!("  frame {i}: stride={stride} pixfmt={:?}", pb.pixfmt());
                        last = Some(bgra);
                    }
                    scrap::Frame::Texture(_) => {
                        println!("  texture frame (vram), 跳过");
                    }
                },
                Err(_) => {}
            }
        }
        match last {
            Some(bgra) => {
                write_bmp(&out, &bgra, w as usize, h as usize).ok();
                println!("[saved] {out} ({} bytes)", bgra.len());
            }
            None => println!("no frame captured"),
        }
        let _ = virtual_display_manager::plug_out_monitor(1, false, true);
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
