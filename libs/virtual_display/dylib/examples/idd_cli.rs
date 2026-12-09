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

/// 打印某个显示器枚举出来的全部模式（排查"请求 3120x2160 实际变 3840x2160"用）
#[cfg(windows)]
fn print_modes(dev: &str) {
    use std::os::windows::ffi::OsStrExt;
    use winapi::um::wingdi::DEVMODEW;
    use winapi::um::winuser::{EnumDisplaySettingsW, ENUM_CURRENT_SETTINGS};
    let name: Vec<u16> = std::ffi::OsStr::new(dev).encode_wide().chain(Some(0)).collect();
    let mut dm: DEVMODEW = unsafe { std::mem::zeroed() };
    dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
    if unsafe { EnumDisplaySettingsW(name.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm) } != 0 {
        println!("  current: {}x{} @{}Hz", dm.dmPelsWidth, dm.dmPelsHeight, dm.dmDisplayFrequency);
    }
    let mut n = 0u32;
    let mut list: std::collections::BTreeSet<(u32, u32, u32)> = Default::default();
    loop {
        let mut d: DEVMODEW = unsafe { std::mem::zeroed() };
        d.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
        if unsafe { EnumDisplaySettingsW(name.as_ptr(), n, &mut d) } == 0 { break; }
        list.insert((d.dmPelsWidth, d.dmPelsHeight, d.dmDisplayFrequency));
        n += 1;
        if n > 500 { break; }
    }
    println!("  total modes: {}", list.len());
    for (w, h, f) in list.iter().rev().take(30) {
        println!("    {}x{} @{}", w, h, f);
    }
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
            "modes" => {
                // 枚举某个显示器支持的全部模式
                let dev = args.get(2).cloned().unwrap_or_default();
                use winapi::um::wingdi::DEVMODEW;
                use winapi::um::winuser::{EnumDisplaySettingsW, ENUM_CURRENT_SETTINGS};
                use std::os::windows::ffi::OsStrExt;
                let name: Vec<u16> = std::ffi::OsStr::new(&dev).encode_wide().chain(Some(0)).collect();
                let mut dm: DEVMODEW = std::mem::zeroed();
                dm.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
                if EnumDisplaySettingsW(name.as_ptr(), ENUM_CURRENT_SETTINGS, &mut dm) != 0 {
                    println!("current: {}x{} @{}Hz", dm.dmPelsWidth, dm.dmPelsHeight, dm.dmDisplayFrequency);
                }
                let mut n = 0u32;
                let mut list: std::collections::BTreeSet<(u32,u32,u32)> = Default::default();
                loop {
                    let mut d: DEVMODEW = std::mem::zeroed();
                    d.dmSize = std::mem::size_of::<DEVMODEW>() as u16;
                    if EnumDisplaySettingsW(name.as_ptr(), n, &mut d) == 0 { break; }
                    list.insert((d.dmPelsWidth, d.dmPelsHeight, d.dmDisplayFrequency));
                    n += 1;
                    if n > 500 { break; }
                }
                println!("total modes: {}", list.len());
                for (w,h,f) in list.iter().rev().take(20) { println!("  {}x{} @{}", w, h, f); }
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
                let edid: u32 = args.get(5).and_then(|s| s.parse().ok()).unwrap_or(0);
                let mut h_dev: idd::HSWDEVICE = std::ptr::null_mut();
                if idd::FALSE == idd::DeviceCreate(&mut h_dev) {
                    println!("create_device: {}", msg());
                }
                // VD_MODES_FIRST=1 时先写模式表再插屏
                if std::env::var("VD_MODES_FIRST").is_ok() {
                    let mut m = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: 60 }];
                    println!("modes-first {} => {}", idx, idd::FALSE != idd::MonitorModesUpdate(idx, 1, m.as_mut_ptr()));
                }
                if idd::FALSE == idd::MonitorPlugIn(idx, edid, 20) {
                    println!("plug_in({}): FAIL {}", idx, msg());
                } else {
                    println!("plug_in({}): ok", idx);
                }
                if std::env::var("VD_NO_MODES").is_ok() {
                    println!("skip modes update");
                    if !h_dev.is_null() { idd::DeviceClose(h_dev); }
                    return;
                }
                let sync: u32 = std::env::var("VD_SYNC").ok().and_then(|s| s.parse().ok()).unwrap_or(60);
                let mut modes = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: sync as idd::DWORD }];
                // 额外塞一个 2560x1440 作为"低档"，看 EDID 首选模式是否限制上限
                if std::env::var("VD_EXTRA_MODE").is_ok() {
                    modes.push(idd::MonitorMode { width: 2560, height: 1440, sync: 60 });
                }
                if idd::FALSE == idd::MonitorModesUpdate(idx, modes.len() as u32, modes.as_mut_ptr()) {
                    println!("modes({}): FAIL {} (count={})", idx, msg(), modes.len());
                } else {
                    println!("modes({}): ok {}x{} (count={})", idx, w, h, modes.len());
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
                if std::env::var("VD_NO_MODES").is_ok() {
                    println!("skip modes update");
                    if !h_dev.is_null() { idd::DeviceClose(h_dev); }
                    return;
                }
                let sync: u32 = std::env::var("VD_SYNC").ok().and_then(|s| s.parse().ok()).unwrap_or(60);
                let mut modes = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: sync as idd::DWORD }];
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
            // 插屏后保持设备句柄存活一段时间，用这段时间查虚拟屏的真实模式表。
            // 排查 3120x2160 被系统拉成 3840x2160 时用：设备句柄一关，IddCx 实例就没了，
            // 再枚举模式只会拿到 0 条。
            "hold" => {
                let idx: u32 = args.get(2).and_then(|s| s.parse().ok()).unwrap_or(1);
                let w: u32 = args.get(3).and_then(|s| s.parse().ok()).unwrap_or(3120);
                let h: u32 = args.get(4).and_then(|s| s.parse().ok()).unwrap_or(2160);
                let secs: u64 = args.get(5).and_then(|s| s.parse().ok()).unwrap_or(30);
                let before: std::collections::HashSet<String> = active_display_names().into_iter().collect();
                println!("before: {:?}", before);
                let mut h_dev: idd::HSWDEVICE = std::ptr::null_mut();
                if idd::FALSE == idd::DeviceCreate(&mut h_dev) {
                    println!("create_device: {}", msg());
                }
                println!("plug_in => {}", idd::FALSE != idd::MonitorPlugIn(idx, 0, 20));
                let mut modes = vec![idd::MonitorMode { width: w as idd::DWORD, height: h as idd::DWORD, sync: 60 }];
                println!("modes   => {}", idd::FALSE != idd::MonitorModesUpdate(idx, 1, modes.as_mut_ptr()));
                let r1 = SetDisplayConfig(0, std::ptr::null(), 0, std::ptr::null(),
                    SDC_TOPOLOGY_EXTEND | SDC_APPLY);
                println!("extend  => {}", r1);
                std::thread::sleep(std::time::Duration::from_millis(1500));
                let after = active_display_names();
                println!("after: {:?}", after);
                // 找新增的那块，打印它枚举出来的全部模式
                let now: std::collections::HashSet<String> = after.iter().cloned().collect();
                let diff: Vec<&String> = now.difference(&before).collect();
                for d in &diff {
                    let dev = d.split(' ').next().unwrap_or("");
                    println!("new display: {}", d);
                    print_modes(dev);
                }
                // 关键验证：系统把模式"吞掉"（枚举里有、current 却是别的尺寸）时，
                // 显式 ChangeDisplaySettingsEx 能不能把它拉回来。
                // 生产代码 activate_super_screen 里就是这一步。
                if let Some(d) = diff.first() {
                    let dev = d.split(' ').next().unwrap_or("");
                    use std::os::windows::ffi::OsStrExt;
                    use winapi::um::winuser::{ChangeDisplaySettingsExW, CDS_UPDATEREGISTRY, CDS_RESET};
                    let name: Vec<u16> = std::ffi::OsStr::new(dev).encode_wide().chain(Some(0)).collect();
                    let mut dm: winapi::um::wingdi::DEVMODEW = std::mem::zeroed();
                    dm.dmSize = std::mem::size_of::<winapi::um::wingdi::DEVMODEW>() as u16;
                    dm.dmPelsWidth = w;
                    dm.dmPelsHeight = h;
                    dm.dmFields = winapi::um::wingdi::DM_PELSWIDTH | winapi::um::wingdi::DM_PELSHEIGHT;
                    let r = ChangeDisplaySettingsExW(name.as_ptr(), &mut dm, std::ptr::null_mut(),
                        CDS_UPDATEREGISTRY | CDS_RESET, std::ptr::null_mut());
                    println!("ChangeDisplaySettingsExW({}x{}) => {}", w, h, r);
                    std::thread::sleep(std::time::Duration::from_millis(800));
                    println!("after apply: {:?}", active_display_names());
                }
                println!("holding device handle for {}s ...", secs);
                std::thread::sleep(std::time::Duration::from_secs(secs));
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










