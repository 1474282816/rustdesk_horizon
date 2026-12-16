// 超级屏端到端自检：直接跑生产代码路径
//   plug_in_monitor(1, 2560x1440)  ->  扩展桌面  ->  找到设备名
// 用法（管理员）：cargo run --example super_screen_check -- 2560 1440
use librustdesk::virtual_display_manager;

// 只有 Windows 才需要枚举显示器；不加 cfg 会让 Linux CI 编 example 时找不到 winapi
#[cfg(windows)]
use std::collections::HashSet;

#[cfg(windows)]
fn active_displays() -> HashSet<String> {
    // 用和 RustDesk 内部一致的口径：只算 ACTIVE 且有有效模式的显示器
    use winapi::um::wingdi::{
        DEVMODEW, DISPLAY_DEVICEW, DISPLAY_DEVICE_ACTIVE, DISPLAY_DEVICE_MIRRORING_DRIVER,
    };
    use winapi::um::winuser::{EnumDisplayDevicesW, EnumDisplaySettingsExW, ENUM_CURRENT_SETTINGS};
    let mut out = HashSet::new();
    let mut i = 0u32;
    unsafe {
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
            let mut dm: DEVMODEW = std::mem::zeroed();
            dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
            if EnumDisplaySettingsExW(dd.DeviceName.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm, 0) == 0 {
                continue;
            }
            if dm.dmPelsWidth == 0 || dm.dmPelsHeight == 0 {
                continue;
            }
            let len = dd.DeviceName.iter().position(|&c| c == 0).unwrap_or(32);
            out.insert(format!(
                "{} ({}x{})",
                String::from_utf16_lossy(&dd.DeviceName[..len]),
                dm.dmPelsWidth,
                dm.dmPelsHeight
            ));
        }
    }
    out
}


#[cfg(windows)]
mod imp {
use super::*;

pub fn run() {
    let w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(2560);
    let h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(1440);

    let before = active_displays();
    println!("[before] {} displays: {:?}", before.len(), before);

    // 1) 插屏（内部会写模式表 + 扩展桌面）
    let modes = vec![virtual_display_manager::MonitorMode { width: w, height: h, sync: 60 }];
    let t0 = std::time::Instant::now();
    match virtual_display_manager::plug_in_monitor(1, modes) {
        Ok(()) => println!("[plug_in] ok ({}ms)", t0.elapsed().as_millis()),
        Err(e) => {
            println!("[plug_in] FAIL: {}", e);
            std::process::exit(1);
        }
    }

    // 2) 等设备名
    let mut name = None;
    for i in 0..60 {
        if let Some(n) = virtual_display_manager::get_virtual_display_name(1) {
            if !n.is_empty() {
                println!("[name] '{}' after {}ms", n, i * 50);
                name = Some(n);
                break;
            }
        }
        std::thread::sleep(std::time::Duration::from_millis(50));
    }

    // 3) 校验
    let after = active_displays();
    println!("[after ] {} displays: {:?}", after.len(), after);
    let diff: Vec<_> = after.difference(&before).collect();
    println!("[diff  ] {:?}", diff);

    match name {
        Some(n) if !diff.is_empty() => {
            println!("\nRESULT: PASS");
            println!("  display name = {}", n);
            println!("  new displays = {:?}", diff);
        }
        Some(n) => {
            println!("\nRESULT: PARTIAL - name found ({}) but no new active display", n);
        }
        None => println!("\nRESULT: FAIL - device name not found"),
    }
}


}

#[cfg(windows)]
fn main() { imp::run() }

#[cfg(not(windows))]
fn main() { println!("windows only"); }
