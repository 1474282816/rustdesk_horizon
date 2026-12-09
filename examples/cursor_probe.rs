// 验证"光标是否被烧进虚拟屏画面"：
//   抓一帧 -> 把鼠标移到 A 点 -> 抓一帧 -> 移到 B 点 -> 抓一帧
// 如果差异像素集中在 A/B 两个小区域，说明光标是画进画面里的（软件光标）。
// 如果两帧几乎一致，说明光标不在画面里（硬件光标 / 独立图层）。
// 用法（管理员）：cargo run --example cursor_probe --release -- 1920 1080
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use scrap::{Capturer, Display, TraitCapturer, TraitPixelBuffer};
    use std::time::Duration;

    fn set_cursor(x: i32, y: i32) {
        unsafe {
            winapi::um::winuser::SetCursorPos(x, y);
        }
    }

    fn grab(display_name: &str, gdi: bool) -> Option<(Vec<u8>, usize, usize)> {
        let displays = Display::all().unwrap_or_default();
        let d = displays.into_iter().find(|d| d.name() == display_name)?;
        let mut c = Capturer::new(d).ok()?;
        if gdi {
            c.set_gdi();
            c.cancel_captureblt();
        }
        // 等一次真正的画面更新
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

    /// 统计差异像素的外接矩形和数量
    fn diff_stats(a: &[u8], b: &[u8], w: usize, h: usize) -> (usize, i32, i32, i32, i32) {
        let (mut n, mut x0, mut y0, mut x1, mut y1) = (0usize, i32::MAX, i32::MAX, -1, -1);
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                if i + 2 >= a.len() || i + 2 >= b.len() {
                    continue;
                }
                // 只看 RGB，容差 8 抗噪
                let d = (a[i] as i32 - b[i] as i32).abs()
                    + (a[i + 1] as i32 - b[i + 1] as i32).abs()
                    + (a[i + 2] as i32 - b[i + 2] as i32).abs();
                if d > 24 {
                    n += 1;
                    let (xx, yy) = (x as i32, y as i32);
                    if xx < x0 { x0 = xx }
                    if yy < y0 { y0 = yy }
                    if xx > x1 { x1 = xx }
                    if yy > y1 { y1 = yy }
                }
            }
        }
        (n, x0, y0, x1, y1)
    }

    pub fn run() {
        let w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(1920);
        let h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(1080);
        let gdi = std::env::var("PROBE_GDI").is_ok();

        let modes = vec![virtual_display_manager::MonitorMode { width: w, height: h, sync: 60 }];
        if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
            println!("[plug_in] FAIL {e}");
            return;
        }
        let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
        println!("[vd] '{name}' gdi={gdi}");
        if name.is_empty() {
            return;
        }
        std::thread::sleep(Duration::from_millis(1500));

        // A 点：画面左上区域；B 点：画面右下区域
        let (ax, ay) = (300, 300);
        let (bx, by) = (w as i32 - 300, h as i32 - 300);

        set_cursor(ax, ay);
        std::thread::sleep(Duration::from_millis(600));
        let Some((fa, fw, fh)) = grab(&name, gdi) else {
            println!("grab A failed");
            let _ = virtual_display_manager::plug_out_monitor(1, false, true);
            return;
        };
        println!("[A] cursor at ({ax},{ay}) frame {fw}x{fh}");

        set_cursor(bx, by);
        std::thread::sleep(Duration::from_millis(600));
        let Some((fb, _, _)) = grab(&name, gdi) else {
            println!("grab B failed");
            let _ = virtual_display_manager::plug_out_monitor(1, false, true);
            return;
        };
        println!("[B] cursor at ({bx},{by})");

        let (n, x0, y0, x1, y1) = diff_stats(&fa, &fb, fw, fh);
        println!("[diff] pixels={n} bbox=({x0},{y0})-({x1},{y1})");
        if n == 0 {
            println!("RESULT: 两帧完全一致 -> 光标不在画面里（硬件光标/独立图层）");
        } else if n < 5000 && (x1 - x0) < 200 && (y1 - y0) < 200 {
            println!(
                "RESULT: 差异集中在一个 {}x{} 的小区域 -> 光标被画进了画面（软件光标）",
                x1 - x0,
                y1 - y0
            );
        } else {
            println!("RESULT: 差异很大（{n} px，{}x{}）-> 画面本身在变，结论不可靠", x1 - x0, y1 - y0);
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
