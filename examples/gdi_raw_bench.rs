// 测裸采集耗时：绕过 scrap 的"内容相同就丢弃"逻辑，直接统计每次 BitBlt / DXGI 拉帧的时间。
// 静止桌面下也能反映真实采集能力。
// 用法（管理员）：cargo run --example gdi_raw_bench --release -- 3120 2080 60
use librustdesk::virtual_display_manager;

#[cfg(windows)]
mod imp {
    use super::*;
    use scrap::{Capturer, Display, TraitCapturer};
    use std::time::{Duration, Instant};

    fn bench(name: &str, display_name: &str, gdi: bool, frames: u32) {
        let displays = Display::all().unwrap_or_default();
        let Some(display) = displays.into_iter().find(|d| d.name() == display_name) else {
            println!("[{name}] display not found");
            return;
        };
        let mut c = match Capturer::new(display) {
            Ok(c) => c,
            Err(e) => {
                println!("[{name}] create failed: {e}");
                return;
            }
        };
        if gdi {
            c.set_gdi();
            c.cancel_captureblt();
        }
        println!("[{name}] gdi={}", c.is_gdi());

        // 预热
        for _ in 0..5 {
            let _ = c.frame(Duration::from_millis(500));
        }

        // 关键：统计"每次 frame() 调用的耗时"，而不是"拿到有效帧的次数"。
        // 内容没变时 frame() 会很快返回 WouldBlock，这部分耗时要算进吞吐。
        let mut total = Duration::ZERO;
        let mut got = 0u32;
        let mut wouldblock = 0u32;
        for _ in 0..frames {
            let t = Instant::now();
            let r = c.frame(Duration::from_millis(500));
            total += t.elapsed();
            match r {
                Ok(_) => got += 1,
                Err(_) => wouldblock += 1,
            }
        }
        let avg_ms = total.as_secs_f64() * 1000.0 / frames as f64;
        let max_fps = if avg_ms > 0.0 { 1000.0 / avg_ms } else { 0.0 };
        println!(
            "[{name}] frames={frames} ok={got} wouldblock={wouldblock} avg={avg_ms:.2}ms -> 理论上限 {max_fps:.1} fps"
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
            return;
        }
        std::thread::sleep(Duration::from_millis(1500));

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
