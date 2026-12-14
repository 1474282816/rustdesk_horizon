// 端到端模拟 connection.rs 的超级屏生命周期：
//   插屏 -> 扩展桌面 -> 隐藏物理屏 -> 拔屏 -> 恢复物理屏
use librustdesk::{platform, virtual_display_manager};

fn list(tag: &str) {
    let ds = scrap::Display::all().unwrap_or_default();
    println!("[{}] {} display(s):", tag, ds.len());
    for d in ds {
        println!("   {} {}x{} origin={:?}", d.name(), d.width(), d.height(), d.origin());
    }
}


#[cfg(windows)]
mod imp {
use super::*;

pub fn run() {
    list("before");

    let modes = vec![virtual_display_manager::MonitorMode { width: 2560, height: 1440, sync: 60 }];
    match virtual_display_manager::plug_in_monitor(1, modes) {
        Ok(_) => println!("[plug_in] ok"),
        Err(e) => { println!("[plug_in] FAIL {}", e); return; }
    }
    if let Err(e) = platform::extend_desktop_to_all_displays() {
        println!("[extend] FAIL {}", e);
    } else { println!("[extend] ok"); }
    std::thread::sleep(std::time::Duration::from_secs(3));
    list("after extend");

    let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
    println!("[name] '{}'", name);
    if name.is_empty() { println!("no name, aborting"); return; }

    let hidden = platform::hide_physical_displays(&name);
    println!("[hide] {} hidden", hidden.len());
    std::thread::sleep(std::time::Duration::from_secs(3));
    list("after hide");

    // 模拟退出：先拔屏，再恢复物理屏（和 connection.rs 的顺序一致）
    match virtual_display_manager::plug_out_monitor(1, false, true) {
        Ok(_) => println!("[plug_out] ok"),
        Err(e) => println!("[plug_out] FAIL {}", e),
    }
    std::thread::sleep(std::time::Duration::from_secs(2));
    list("after plug_out");

    platform::restore_hidden_displays(&hidden);
    println!("[restore] done");
    std::thread::sleep(std::time::Duration::from_secs(3));
    list("after restore");
}

}

#[cfg(windows)]
fn main() { imp::run() }

#[cfg(not(windows))]
fn main() { println!("windows only"); }
