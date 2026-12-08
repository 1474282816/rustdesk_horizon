// 虚拟显示器命令行测试工具：排查插屏 / 扩展桌面 / 设备名探测整条链路
#[cfg(windows)]
use dylib_virtual_display::win10::idd;
#[cfg(windows)]
use std::ffi::CStr;
#[cfg(windows)]
use winapi::um::wingdi::*;

#[cfg(windows)]
unsafe fn msg() -> String {
    CStr::from_ptr(idd::GetLastMsg()).to_string_lossy().into_owned()
}

#[cfg(windows)]
extern "system" {
    fn SetDisplayConfig(np: u32, p: *const DISPLAYCONFIG_PATH_INFO, nm: u32, m: *const DISPLAYCONFIG_MODE_INFO, flags: u32) -> i32;
}

/// 列出当前所有"活动且带有效模式"的显示器设备名（和 RustDesk 内部枚举口径一致）
#[cfg(windows)]
fn active_display_names() -> Vec<String> {
    use winapi::um::wingdi::{DISPLAY_DEVICEW, DISPLAY_DEVICE_ACTIVE, DISPLAY_DEVICE_MIRRORING_DRIVER, DEVMODEW};
    use winapi::um::winuser::ENUM_CURRENT_SETTINGS;
    use winapi::um::winuser::{EnumDisplayDevicesW, EnumDisplaySettingsExW};
    let mut out = Vec::new();
    let mut i = 0u32;
    loop {
        let mut dd: DISPLAY_DEVICEW = unsafe { std::mem::zeroed() };
        dd.cb = std::mem::size_of::<DISPLAY_DEVICEW>() as u32;
        if unsafe { EnumDisplayDevicesW(std::ptr::null(), i, &mut dd, 0) } == 0 { break; }
        i += 1;
        if dd.StateFlags & DISPLAY_DEVICE_ACTIVE == 0
            || dd.StateFlags & DISPLAY_DEVICE_MIRRORING_DRIVER > 0 { continue; }
        let mut dm: DEVMODEW = unsafe { std::mem::zeroed() };
        dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
        if unsafe { EnumDisplaySettingsExW(dd.DeviceName.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm, 0) } == 0 { continue; }
        if dm.dmPelsWidth == 0 || dm.dmPelsHeight == 0 { continue; }
        let len = dd.DeviceName.iter().position(|&c| c == 0).unwrap_or(32);
        out.push(format!("{} ({}x{})", String::from_utf16_lossy(&dd.DeviceName[..len]), dm.dmPelsWidth, dm.dmPelsHeight));
    }
    out
}

fn main() {
    #[cfg(windows)]
    unsafe {
        let args: Vec<String> = std::env::args().collect();
        let cmd = args.get(1).map(|s| s.as_str()).unwrap_or("status");
        match cmd {
            "list" => {
                for n in active_display_names() { println!("  {}", n); }
            }
            "extend" => {
                let r = SetDisplayConfig(0, std::ptr::null(), 0, std::ptr::null(),
                    SDC_TOPOLOGY_EXTEND | SDC_APPLY | SDC_SAVE_TO_DATABASE);
                println!("extend => {}", r);
            }
            "in" => {
                let idx: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1);
                let w: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(1920);
                let h: u32 = args.get(4).and_then(|s| s.parse().ok()).unwrap_or(1080);
                let mut h_dev: idd::HSWDEVICE = std::ptr::null_mut();
                if idd::FALSE == idd::DeviceCreate(&mut h_dev) {
                    println!("create_device: {}", msg());
                }
                if idd::FALSE == idd::MonitorPlugIn(idx, 0, 20) {
                    println!("plug_in({}): FAIL {}", idx, msg());
                } else {
                    println!("plug_in({}): ok", idx);
                }
                let mut modes = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: 60 }];
                if idd::FALSE == idd::MonitorModesUpdate(idx, 1, modes.as_mut_ptr()) {
                    println!("modes({}): FAIL {}", idx, msg());
                } else {
                    println!("modes({}): ok {}x{}", idx, w, h);
                }
                if !h_dev.is_null() { idd::DeviceClose(h_dev); }
            }
            "out" => {
                let idx: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1);
                let mut h_dev: idd::HSWDEVICE = std::ptr::null_mut();
                idd::DeviceCreate(&mut h_dev);
                if idd::FALSE == idd::MonitorPlugOut(idx) {
                    println!("plug_out({}): FAIL {}", idx, msg());
                } else {
                    println!("plug_out({}): ok", idx);
                }
                if !h_dev.is_null() { idd::DeviceClose(h_dev); }
            }
            // 完整链路：枚举 → 插屏 → 写模式 → 扩展桌面 → 再枚举找新增
            "full" => {
                let idx: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1);
                let w: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(2560);
                let h: u32 = args.get(4).and_then(|s| s.parse().ok()).unwrap_or(1440);
                let before: std::collections::HashSet<String> = active_display_names().into_iter().collect();
                println!("before: {:?}", before);

                let mut h_dev: idd::HSWDEVICE = std::ptr::null_mut();
                idd::DeviceCreate(&mut h_dev);
                println!("plug_in => {}", idd::FALSE != idd::MonitorPlugIn(idx, 0, 20));
                let mut modes = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: 60 }];
                println!("modes   => {}", idd::FALSE != idd::MonitorModesUpdate(idx, 1, modes.as_mut_ptr()));

                let t0 = std::time::Instant::now();
                let r1 = SetDisplayConfig(0, std::ptr::null(), 0, std::ptr::null(),
                    SDC_TOPOLOGY_EXTEND | SDC_APPLY);
                println!("extend(APPLY only)      => {} ({}ms)", r1, t0.elapsed().as_millis());
                let r2 = SetDisplayConfig(0, std::ptr::null(), 0, std::ptr::null(),
                    SDC_TOPOLOGY_EXTEND | SDC_APPLY | SDC_SAVE_TO_DATABASE);
                println!("extend(APPLY|SAVE)      => {} ({}ms)", r2, t0.elapsed().as_millis());
                let r3 = SetDisplayConfig(0, std::ptr::null(), 0, std::ptr::null(),
                    SDC_TOPOLOGY_EXTEND | SDC_APPLY | SDC_VALIDATE);
                println!("extend(APPLY|VALIDATE)  => {} ({}ms)", r3, t0.elapsed().as_millis());

                let mut found = String::new();
                for i in 0..60 {
                    let now: std::collections::HashSet<String> = active_display_names().into_iter().collect();
                    let diff: Vec<&String> = now.difference(&before).collect();
                    if diff.len() == 1 { found = diff[0].clone(); println!("found after {}ms", i * 50); break; }
                    if diff.len() > 1 { println!("multi diff: {:?}", diff); found = diff[0].clone(); break; }
                    std::thread::sleep(std::time::Duration::from_millis(50));
                }
                println!("RESULT name = '{}'", found);
                println!("after: {:?}", active_display_names());
                if !h_dev.is_null() { idd::DeviceClose(h_dev); }
            }
            _ => {
                let mut created = idd::FALSE;
                idd::IsDeviceCreated(&mut created);
                println!("is_device_created: {}", created != idd::FALSE);
                println!("last_msg: {}", msg());
                println!("active displays:");
                for n in active_display_names() { println!("  {}", n); }
            }
        }
    }
    #[cfg(not(windows))]
    println!("windows only");
}



