// 采集性能 / 光标实测：对超级屏分别用 GDI 和 DXGI 各抓 N 帧，测实际帧率。
// 用法（管理员）：cargo run --example capture_bench --release -- 3120 2080 60
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use scrap::{Capturer, Display, TraitCapturer};
    use std::time::{Duration, Instant};

    fn bench(name: &str, display_name: &str, gdi: bool, frames: u32) {
        // Display 不实现 Clone，每次重新从枚举里取（同一个设备名）
        let displays = Display::all().unwrap_or_default();
        let Some(display) = displays.into_iter().find(|d| d.name() == display_name) else {
            println!("[{name}] display not found");
            return;
        };
        let mut c = match Capturer::new(display) {
            Ok(c) => c,
            Err(e) => {
                println!("[{name}] create capturer failed: {e}");
                return;
            }
        };
        if gdi {
            if !c.is_gdi() {
                c.set_gdi();
            }
            c.cancel_captureblt();
        } else if c.is_gdi() {
            // DXGI 模式下如果底层已经回退到 GDI，说明拿不到 duplication
            println!("[{name}] WARNING: fell back to GDI");
        }
        let actual_gdi = c.is_gdi();

        // 预热：丢前 5 帧，避免首帧建 staging 纹理的开销算进来
        for _ in 0..5 {
            let _ = c.frame(Duration::from_millis(500));
        }
        let t0 = Instant::now();
        let mut ok = 0u32;
        for _ in 0..frames {
            match c.frame(Duration::from_millis(500)) {
                Ok(_) => ok += 1,
                Err(_) => {}
            }
        }
        let el = t0.elapsed();
        let fps = if el.as_secs_f64() > 0.0 {
            ok as f64 / el.as_secs_f64()
        } else {
            0.0
        };
        println!(
            "[{name}] gdi={} ok={}/{} elapsed={:.2}s fps={:.1}",
            actual_gdi,
            ok,
            frames,
            el.as_secs_f64(),
            fps
        );
    }

    pub fn run() {
        let w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(3120);
        let h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(2080);
        let frames: u32 = std::env::args().nth(3).and_then(|s| s.parse().ok()).unwrap_or(60);

        let modes = vec![virtual_display_manager::MonitorMode { width: w, height: h, sync: 60 }];
        if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
            println!("[plug_in] FAIL {e}");
            return;
        }
        let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
        println!("[vd] '{name}'");
        if name.is_empty() {
            println!("no name");
            return;
        }

        let displays = Display::all().unwrap_or_default();
        if !displays.iter().any(|d| d.name() == name) {
            println!("display {name} not found");
            return;
        }

        bench("GDI ", &name, true, frames);
        bench("DXGI", &name, false, frames);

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
