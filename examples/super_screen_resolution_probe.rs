// 超级屏分辨率探针：按 connection.rs::activate_super_screen 的真实顺序逐步执行，
// 每步之后打印虚拟屏当前分辨率，用来定位"请求 3120x2160 却变成 3840x2160"发生在哪一步。
// 用法（管理员）：cargo run --example super_screen_resolution_probe -- 3120 2160
use librustdesk::virtual_display_manager;

fn list(tag: &str) {
    let ds = scrap::Display::all().unwrap_or_default();
    let mut s = String::new();
    for d in ds {
        s.push_str(&format!(
            "{}={}x{} ",
            d.name(),
            d.width(),
            d.height()
        ));
    }
    println!("[{tag}] {s}");
}

/// 物理像素直读：走 EnumDisplaySettingsExW(ENUM_CURRENT_SETTINGS)，
/// 不受 DPI 缩放影响（scrap 返回的是逻辑像素，3120x2160@200% 会显示成 1560x1080）。
#[cfg(windows)]
fn list_physical(tag: &str) {
    use winapi::um::wingdi::{
        DEVMODEW, DISPLAY_DEVICEW, DISPLAY_DEVICE_ACTIVE, DISPLAY_DEVICE_MIRRORING_DRIVER,
    };
    use winapi::um::winuser::{EnumDisplayDevicesW, EnumDisplaySettingsExW, ENUM_CURRENT_SETTINGS};
    let mut out = Vec::new();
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
            let mut dm: DEVMODEW = std::mem::zeroed();
            dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
            if EnumDisplaySettingsExW(dd.DeviceName.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm, 0) == 0 {
                continue;
            }
            let len = dd.DeviceName.iter().position(|&c| c == 0).unwrap_or(32);
            let name = String::from_utf16_lossy(&dd.DeviceName[..len]);
            out.push(format!("{}={}x{}", name, dm.dmPelsWidth, dm.dmPelsHeight));
        }
    }
    println!("[{tag}-物理] {}", out.join(" "));
}

#[cfg(windows)]
mod imp {
    use super::*;
    use librustdesk::platform;

    pub fn run() {
        // 说明：EnumDisplaySettingsExW(ENUM_CURRENT_SETTINGS) 返回的 dmPelsWidth/Height
        // 就是物理像素，和进程 DPI 感知级别无关，所以这里不需要额外声明 DPI 感知。
        let w: u32 = std::env::args().nth(1).and_then(|s| s.parse().ok()).unwrap_or(3120);
        let h: u32 = std::env::args().nth(2).and_then(|s| s.parse().ok()).unwrap_or(2160);

        list("before");
        list_physical("before");

        // 1) 插屏 + 写模式表 + 扩展桌面
        // PROBE_RAW=1 时绕过已修复的封装，直接调裸接口：
        // 这样扩展桌面之后的分辨率就是"系统自己挑的"，用来验证 apply_verified 能不能纠正。
        if std::env::var("PROBE_RAW").is_ok() {
            let raw = vec![virtual_display::MonitorMode { width: w as _, height: h as _, sync: 60 }];
            // 裸接口要求先建软件设备（生产路径由 prepare_driver 做）
            if let Err(e) = virtual_display::create_device() {
                println!("[raw create_device] {e}");
            }
            if let Err(e) = virtual_display::plug_in_monitor(1) {
                println!("[raw plug_in] FAIL {e}");
                return;
            }
            if let Err(e) = virtual_display::update_monitor_modes(1, &raw) {
                println!("[raw modes] FAIL {e}");
            }
            if let Err(e) = platform::extend_desktop_to_all_displays() {
                println!("[raw extend] FAIL {e}");
            }
            println!("[raw] plugged in without applying resolution");
        } else {
            let modes = vec![virtual_display_manager::MonitorMode { width: w, height: h, sync: 60 }];
            if let Err(e) = virtual_display_manager::plug_in_monitor(1, modes) {
                println!("[plug_in] FAIL {e}");
                return;
            }
            println!("[plug_in] ok");
        }
        std::thread::sleep(std::time::Duration::from_millis(1500));
        list("after plug_in");
        list_physical("after plug_in");

        let name = virtual_display_manager::get_virtual_display_name(1).unwrap_or_default();
        println!("[name] '{name}'");
        // 裸路径下 get_virtual_display_name 拿不到名字（它只认生产路径写入的记录），
        // 这里直接从系统枚举里找"新增的那块"，和生产代码 get_new_device_name 口径一致。
        let name = if name.is_empty() {
            let mut found = String::new();
            for _ in 0..40 {
                if let Ok(ds) = scrap::Display::all() {
                    if let Some(d) = ds.iter().find(|d| d.name() != "\\\\.\\DISPLAY1" && d.width() > 0) {
                        found = d.name();
                        break;
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(100));
            }
            println!("[name-fallback] '{found}'");
            found
        } else {
            name
        };
        if name.is_empty() {
            println!("no name, aborting");
            return;
        }

        // 2) 显式应用目标分辨率并回读校验（生产代码 activate_super_screen 的第二步）
        // 先打印 plug_in 之后系统自己挑的结果：如果已经不是目标尺寸，
        // 下面的 apply_verified 就是在真正救场。
        list_physical("before apply (系统自选)");
        match platform::apply_resolution_verified(&name, w as usize, h as usize, 4) {
            Ok(()) => println!("[apply_verified] ok -> {}x{}", w, h),
            Err(e) => println!("[apply_verified] FAIL {e}"),
        }
        std::thread::sleep(std::time::Duration::from_millis(800));
        list("after change_resolution");
        list_physical("after change_resolution");

        // 3) 设为主屏
        match platform::set_primary_display(&name) {
            Ok(()) => println!("[set_primary] ok"),
            Err(e) => println!("[set_primary] FAIL {e}"),
        }
        std::thread::sleep(std::time::Duration::from_millis(800));
        list("after set_primary");
        list_physical("after set_primary");

        // 4) 隐藏物理屏（这一步会 ChangeDisplaySettingsEx 改拓扑，最容易把分辨率打回去）
        let hidden = platform::hide_physical_displays(&name);
        println!("[hide] {} hidden", hidden.len());
        std::thread::sleep(std::time::Duration::from_millis(1200));
        list("after hide");
        list_physical("after hide");

        // 5) 收尾：恢复物理屏并拔屏，保持机器干净
        platform::restore_hidden_displays(&hidden);
        std::thread::sleep(std::time::Duration::from_millis(800));
        if let Err(e) = virtual_display_manager::plug_out_monitor(1, false, true) {
            println!("[plug_out] FAIL {e}");
        }
        std::thread::sleep(std::time::Duration::from_millis(1200));
        list("after cleanup");
        list_physical("after cleanup");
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
