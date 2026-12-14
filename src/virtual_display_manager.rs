use hbb_common::{bail, log, ResultType};
use std::sync::Mutex;

#[cfg(windows)]
use base::platform::windows::is_windows_version_or_greater;

// Cross-platform MonitorMode type
#[derive(Debug, Copy, Clone)]
pub struct MonitorMode {
    pub width: u32,
    pub height: u32,
    pub sync: u32,
}

// This string is defined here.
//  https://github.com/rustdesk-org/RustDeskIddDriver/blob/b370aad3f50028b039aad211df60c8051c4a64d6/RustDeskIddDriver/RustDeskIddDriver.inf#LL73C1-L73C40
pub const RUSTDESK_IDD_DEVICE_STRING: &'static str = "RustDeskIddDriver Device\0";
pub const AMYUNI_IDD_DEVICE_STRING: &'static str = "USB Mobile Monitor Virtual Display\0";

// 超级屏需要运行期任意分辨率（如 3120x2080）和模式热更新，
// Amyuni usbmmidd 的模式表是固定的，无法满足；默认改走 RustDesk IDD。
#[cfg(windows)]
const IDD_IMPL: &str = IDD_IMPL_RUSTDESK;
#[cfg(windows)]
const IDD_IMPL_RUSTDESK: &str = "rustdesk_idd";
const IDD_IMPL_AMYUNI: &str = "amyuni_idd";
const IDD_PLUG_OUT_ALL_INDEX: i32 = -1;

// RustDesk IDD 驱动原始 EDID 冒充 Dell S2719DGF（原生 2560x1440）。
// 实测（Win11 26300）请求超过 EDID 上限时：
//   - MonitorModesUpdate 返回成功，但显示器不会真正激活
//   - SetDisplayConfig(SDC_TOPOLOGY_EXTEND) 返回 1610 (ERROR_BAD_CONFIGURATION)
// 整个超级屏链路因此静默失败。
//
// 我们的测试包里把驱动 EDID 的 DTD 改成了 3840x2160（见 SuperScreen-驱动说明.md），
// 所以上限随之提到 4K。若拿到的是未打补丁的驱动，实际能用的上限还是 2560x1440，
// 下面的 clamp 逻辑会兜底，不会让链路崩掉。
#[cfg(windows)]
pub const VD_MAX_WIDTH: u32 = 3840;
#[cfg(windows)]
pub const VD_MAX_HEIGHT: u32 = 2160;

/// 把请求分辨率等比缩到驱动支持的上限内（保持宽高比，偶数对齐）。
#[cfg(windows)]
pub fn clamp_to_driver_limit(w: u32, h: u32) -> (u32, u32) {
    if w == 0 || h == 0 {
        return (VD_MAX_WIDTH, VD_MAX_HEIGHT);
    }
    if w <= VD_MAX_WIDTH && h <= VD_MAX_HEIGHT {
        return (w, h);
    }
    let sw = VD_MAX_WIDTH as f64 / w as f64;
    let sh = VD_MAX_HEIGHT as f64 / h as f64;
    let s = sw.min(sh);
    let nw = ((w as f64 * s).floor() as u32).max(640) & !1;
    let nh = ((h as f64 * s).floor() as u32).max(480) & !1;
    (nw, nh)
}

#[cfg(windows)]
lazy_static::lazy_static! {
    // 运行期实际生效的实现：RustDesk IDD 安装/插屏失败时降级到 Amyuni
    static ref ACTIVE_IDD: Mutex<Option<&'static str>> = Mutex::new(None);
}

/// 当前实际生效的虚拟屏实现（默认 RustDesk IDD，失败后可能是 Amyuni）。
#[cfg(windows)]
pub fn active_idd() -> &'static str {
    ACTIVE_IDD.lock().unwrap().unwrap_or(IDD_IMPL)
}

lazy_static::lazy_static! {
    static ref CUSTOM_VD_RESOLUTION: Mutex<Option<(u32, u32)>> = Mutex::new(None);
}

pub fn set_custom_resolution(w: u32, h: u32) {
    *CUSTOM_VD_RESOLUTION.lock().unwrap() = Some((w, h));
}

pub fn take_custom_resolution() -> Option<(u32, u32)> {
    // Clone instead of take: multiple concurrent plug_in_monitor calls
    // (e.g. adding several virtual displays) must all get the resolution.
    CUSTOM_VD_RESOLUTION.lock().unwrap().clone()
}

pub fn clear_custom_resolution() {
    *CUSTOM_VD_RESOLUTION.lock().unwrap() = None;
}

// =========================================================================
// VdController — virtual display toggle state machine
//
// Encapsulates the defer/skip/create decision logic so it can be shared
// between connection.rs (production) and unit tests (verification).
// The controller is a pure state machine: it returns *decisions* that the
// caller translates into real operations (plug_in_monitor, etc.).
// =========================================================================

use std::time::{Duration, Instant};

/// Action that the caller should take after a toggle or timeout.
#[derive(Debug, Clone, PartialEq)]
pub enum VdDecision {
    /// Create a virtual display at this resolution.
    Create { display: i32, width: u32, height: u32 },
    /// Remove a virtual display.
    Remove { display: i32 },
    /// Toggle was deferred — waiting for client resolution.
    Deferred { display: i32 },
    /// Toggle was skipped (already active or already pending).
    Skipped { display: i32, reason: &'static str },
}

/// Default timeout before processing deferred toggles with default resolution.
/// Desktop clients never send `#vd_res`, so this ensures they aren't stuck.
/// Mobile clients send `#vd_res` after the first video frame arrives, which
/// can take 15-20s (video init + encoding + network + decoding on phone).
/// 30s provides ample margin for slow connections.
const VD_DEFER_TIMEOUT_SECS: u64 = 30;
/// Default resolution used when no client resolution is provided.
const VD_DEFAULT_WIDTH: u32 = 1920;
const VD_DEFAULT_HEIGHT: u32 = 1080;

/// Pure state machine for virtual display toggle decisions.
///
/// Used by `Connection` in connection.rs to decide whether to create,
/// defer, or skip a virtual display toggle request.
pub struct VdController {
    resolution: Option<(u32, u32)>,
    active_indices: Vec<i32>,
    pending_toggles: Vec<i32>,
    pending_deadline: Option<Instant>,
}

impl VdController {
    pub fn new() -> Self {
        Self {
            resolution: None,
            active_indices: Vec::new(),
            pending_toggles: Vec::new(),
            pending_deadline: None,
        }
    }

    /// Process a toggle request. Returns the decision the caller should act on.
    pub fn toggle(&mut self, display: i32, on: bool) -> VdDecision {
        if on {
            // Dedup: skip if display is already active.
            if self.active_indices.contains(&display) {
                return VdDecision::Skipped {
                    display,
                    reason: "already active",
                };
            }

            if self.resolution.is_none() {
                // No resolution known yet. Defer creation.
                if !self.pending_toggles.contains(&display) {
                    self.pending_toggles.push(display);
                    if self.pending_deadline.is_none() {
                        self.pending_deadline =
                            Some(Instant::now() + Duration::from_secs(VD_DEFER_TIMEOUT_SECS));
                    }
                    VdDecision::Deferred { display }
                } else {
                    VdDecision::Skipped {
                        display,
                        reason: "already pending",
                    }
                }
            } else {
                let (w, h) = self.resolution.unwrap();
                self.active_indices.push(display);
                VdDecision::Create {
                    display,
                    width: w,
                    height: h,
                }
            }
        } else {
            self.active_indices.retain(|&i| i != display);
            VdDecision::Remove { display }
        }
    }

    /// Store the client's native resolution and process all deferred toggles.
    /// Returns the list of decisions (one per deferred toggle).
    pub fn handle_resolution(&mut self, w: u32, h: u32) -> Vec<VdDecision> {
        self.resolution = Some((w, h));
        self.pending_deadline = None;
        let pending: Vec<i32> = self.pending_toggles.drain(..).collect();
        pending.into_iter().map(|d| self.toggle(d, true)).collect()
    }

    /// Check if deferred toggles should be processed due to timeout.
    /// Returns decisions if the deadline has passed, empty vec otherwise.
    pub fn check_timeout(&mut self) -> Vec<VdDecision> {
        if let Some(deadline) = self.pending_deadline {
            if Instant::now() >= deadline && !self.pending_toggles.is_empty() {
                self.resolution = Some((VD_DEFAULT_WIDTH, VD_DEFAULT_HEIGHT));
                self.pending_deadline = None;
                let pending: Vec<i32> = self.pending_toggles.drain(..).collect();
                return pending
                    .into_iter()
                    .map(|d| self.toggle(d, true))
                    .collect();
            }
        }
        Vec::new()
    }

    /// Connection close: return indices of active displays to clean up.
    pub fn close(&mut self) -> Vec<i32> {
        let indices: Vec<i32> = self.active_indices.drain(..).collect();
        self.pending_toggles.clear();
        self.pending_deadline = None;
        indices
    }

    /// Access active display indices (for refresh_video_display, etc.).
    pub fn active_indices(&self) -> &[i32] {
        &self.active_indices
    }

    /// Check if there are pending deferred toggles.
    pub fn has_pending(&self) -> bool {
        !self.pending_toggles.is_empty()
    }

    /// Get the stored resolution (if any).
    pub fn resolution(&self) -> Option<(u32, u32)> {
        self.resolution
    }

    /// Roll back a Create decision that failed to execute.
    /// Removes the display from active_indices so a future toggle
    /// won't be skipped with "already active".
    pub fn rollback_create(&mut self, display: i32) {
        self.active_indices.retain(|&i| i != display);
    }

    /// Force the pending deadline to a specific instant (for testing).
    #[cfg(test)]
    pub fn set_pending_deadline(&mut self, deadline: Instant) {
        self.pending_deadline = deadline.into();
    }
}

#[cfg(windows)]
pub fn is_amyuni_idd() -> bool {
    active_idd() == IDD_IMPL_AMYUNI
}

pub fn get_cur_device_string() -> &'static str {
    match active_idd() {
        IDD_IMPL_RUSTDESK => RUSTDESK_IDD_DEVICE_STRING,
        IDD_IMPL_AMYUNI => AMYUNI_IDD_DEVICE_STRING,
        _ => "",
    }
}

pub fn is_virtual_display_supported() -> bool {
    #[cfg(target_os = "windows")]
    {
        is_windows_version_or_greater(10, 0, 19041, 0, 0)
    }
    #[cfg(not(target_os = "windows"))]
    {
        false
    }
}

pub fn plug_in_headless() -> ResultType<()> {
    match IDD_IMPL {
        IDD_IMPL_RUSTDESK => rustdesk_idd::plug_in_headless(),
        IDD_IMPL_AMYUNI => amyuni_idd::plug_in_headless(),
        _ => bail!("Unsupported virtual display implementation."),
    }
}

pub fn get_platform_additions() -> serde_json::Map<String, serde_json::Value> {
    let mut map = serde_json::Map::new();
    if !crate::platform::windows::is_self_service_running() {
        return map;
    }
    map.insert("idd_impl".into(), serde_json::json!(IDD_IMPL));
    match IDD_IMPL {
        IDD_IMPL_RUSTDESK => {
            let virtual_displays = rustdesk_idd::get_virtual_displays();
            if !virtual_displays.is_empty() {
                map.insert(
                    "rustdesk_virtual_displays".into(),
                    serde_json::json!(virtual_displays),
                );
            }
        }
        IDD_IMPL_AMYUNI => {
            let c = amyuni_idd::get_monitor_count();
            if c > 0 {
                map.insert("amyuni_virtual_displays".into(), serde_json::json!(c));
            }
        }
        _ => {}
    }
    map
}

#[inline]
pub fn plug_in_monitor(idx: u32, modes: Vec<MonitorMode>) -> ResultType<()> {
    #[cfg(windows)]
    {
        // 先按驱动 EDID 上限（2560x1440）等比缩放，
        // 否则超过上限时插屏不报错但屏不激活、扩展桌面返回 1610，整条链路静默失败。
        let modes: Vec<MonitorMode> = modes
            .into_iter()
            .map(|m| {
                let (w, h) = clamp_to_driver_limit(m.width, m.height);
                if w != m.width || h != m.height {
                    log::info!(
                        "virtual display resolution {}x{} exceeds driver limit, clamped to {}x{}",
                        m.width,
                        m.height,
                        w,
                        h
                    );
                }
                MonitorMode {
                    width: w,
                    height: h,
                    sync: m.sync,
                }
            })
            .collect();
        let vd_modes: Vec<virtual_display::MonitorMode> = modes
            .into_iter()
            .map(|m| virtual_display::MonitorMode {
                width: m.width as _,
                height: m.height as _,
                sync: m.sync as _,
            })
            .collect();
        return match IDD_IMPL {
            IDD_IMPL_RUSTDESK => match rustdesk_idd::plug_in_index_modes(idx, vd_modes) {
                Ok(()) => {
                    *ACTIVE_IDD.lock().unwrap() = Some(IDD_IMPL_RUSTDESK);
                    Ok(())
                }
                Err(e) => {
                    // IDD 装不上或插屏失败时降级到 Amyuni：
                    // 模式表固定，但至少还能出画面，不至于整条链路不可用
                    log::warn!("rustdesk idd plug in failed: {}, fallback to amyuni", e);
                    let ret = amyuni_idd::plug_in_monitor();
                    if ret.is_ok() {
                        *ACTIVE_IDD.lock().unwrap() = Some(IDD_IMPL_AMYUNI);
                    }
                    ret
                }
            },
            IDD_IMPL_AMYUNI => {
                let ret = amyuni_idd::plug_in_monitor();
                if ret.is_ok() {
                    *ACTIVE_IDD.lock().unwrap() = Some(IDD_IMPL_AMYUNI);
                }
                ret
            }
            _ => bail!("Unsupported virtual display implementation."),
        };
    }
    #[cfg(target_os = "linux")]
    {
        return linux_evdi::plug_in_monitor(idx, &modes);
    }
    #[cfg(target_os = "macos")]
    {
        return macos_cg_virtual::plug_in_monitor(idx, &modes);
    }
    #[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
    {
        let _ = (idx, modes);
        bail!("Virtual display not supported on this platform.")
    }
}

/// 取某个虚拟显示器索引对应的设备名（例如 `\\.\DISPLAY12`），
/// 用于在系统显示器列表里定位刚插上的那块虚拟屏。
#[cfg(windows)]
pub fn get_virtual_display_name(index: u32) -> Option<String> {
    if active_idd() == IDD_IMPL_AMYUNI {
        amyuni_idd::get_display_name(index)
    } else {
        rustdesk_idd::get_display_name(index)
    }
}

pub fn plug_out_monitor(index: i32, force_all: bool, force_one: bool) -> ResultType<()> {
    #[cfg(windows)]
    {
        return match active_idd() {
            IDD_IMPL_RUSTDESK => {
                let indices = if index == IDD_PLUG_OUT_ALL_INDEX {
                    rustdesk_idd::get_virtual_displays()
                } else {
                    vec![index as _]
                };
                rustdesk_idd::plug_out_peer_request(&indices)
            }
            IDD_IMPL_AMYUNI => amyuni_idd::plug_out_monitor(index, force_all, force_one),
            _ => bail!("Unsupported virtual display implementation."),
        };
    }
    #[cfg(target_os = "linux")]
    {
        let _ = (force_all, force_one);
        return linux_evdi::plug_out_monitor(index);
    }
    #[cfg(target_os = "macos")]
    {
        let _ = (force_all, force_one);
        return macos_cg_virtual::plug_out_monitor(index);
    }
    #[cfg(not(any(windows, target_os = "linux", target_os = "macos")))]
    {
        let _ = (index, force_all, force_one);
        bail!("Virtual display not supported on this platform.")
    }
}

pub fn plug_in_peer_request(modes: Vec<Vec<virtual_display::MonitorMode>>) -> ResultType<Vec<u32>> {
    match IDD_IMPL {
        IDD_IMPL_RUSTDESK => rustdesk_idd::plug_in_peer_request(modes),
        IDD_IMPL_AMYUNI => {
            amyuni_idd::plug_in_monitor()?;
            Ok(vec![0])
        }
        _ => bail!("Unsupported virtual display implementation."),
    }
}

pub fn plug_out_monitor_indices(
    indices: &[u32],
    force_all: bool,
    force_one: bool,
) -> ResultType<()> {
    match IDD_IMPL {
        IDD_IMPL_RUSTDESK => rustdesk_idd::plug_out_peer_request(indices),
        IDD_IMPL_AMYUNI => {
            for _idx in indices.iter() {
                amyuni_idd::plug_out_monitor(0, force_all, force_one)?;
            }
            Ok(())
        }
        _ => bail!("Unsupported virtual display implementation."),
    }
}

pub fn reset_all() -> ResultType<()> {
    match IDD_IMPL {
        IDD_IMPL_RUSTDESK => rustdesk_idd::reset_all(),
        IDD_IMPL_AMYUNI => amyuni_idd::reset_all(),
        _ => bail!("Unsupported virtual display implementation."),
    }
}

pub mod rustdesk_idd {
    use super::windows;
    use hbb_common::{bail, lazy_static, log, ResultType};
    use std::{
        collections::{HashMap, HashSet},
        sync::{Arc, Mutex},
    };

    // virtual display index range: 0 - 2 are reserved for headless and other special uses.
    const VIRTUAL_DISPLAY_INDEX_FOR_HEADLESS: u32 = 0;
    const VIRTUAL_DISPLAY_START_FOR_PEER: u32 = 1;
    const VIRTUAL_DISPLAY_MAX_COUNT: u32 = 5;

    lazy_static::lazy_static! {
        static ref VIRTUAL_DISPLAY_MANAGER: Arc<Mutex<VirtualDisplayManager>> =
            Arc::new(Mutex::new(VirtualDisplayManager::default()));
    }

    #[derive(Default)]
    struct VirtualDisplayManager {
        headless_index_name: Option<(u32, String)>,
        peer_index_name: HashMap<u32, String>,
        is_driver_installed: bool,
    }

    impl VirtualDisplayManager {
        fn prepare_driver(&mut self) -> ResultType<()> {
            if !self.is_driver_installed {
                self.install_update_driver()?;
            }
            Ok(())
        }

        fn install_update_driver(&mut self) -> ResultType<()> {
            // 设备已经存在（服务进程早先建过、或设备是持久化的软件设备）时，
            // SwDeviceCreate 会返回 0x800700b7 "Cannot create a file when that file already exists"。
            // 老代码只匹配 "Device is already created" 这一种文案，匹配不到就 bail，
            // 结果整个插屏链路在真机上直接失败且被上层吞掉。这里先查状态，再按错误码兜底。
            if virtual_display::is_device_created() {
                self.is_driver_installed = true;
                return Ok(());
            }
            // 设备还没建过，说明驱动也没装过：先信任自签名证书再建设备。
            // 少了这步 InstallUpdate 会因为签名链验不过直接失败。
            crate::platform::windows::install_driver_cert().ok();
            if let Err(e) = virtual_display::create_device() {
                let msg = e.to_string();
                let already_exists = msg.contains("already created")
                    || msg.contains("already exists")
                    || msg.contains("0x800700b7")
                    || msg.contains("0x800700B7");
                if !already_exists {
                    bail!("Create device failed {}", msg);
                }
            }
            // 设备刚建好，驱动文件（INF）需要装一次；已装过会走更新分支，代价很小
            let mut _reboot_required = false;
            virtual_display::install_update_driver(&mut _reboot_required)?;
            self.is_driver_installed = true;
            Ok(())
        }

        fn plug_in_monitor(index: u32, modes: &[virtual_display::MonitorMode]) -> ResultType<()> {
            if let Err(e) = virtual_display::plug_in_monitor(index) {
                bail!("Plug in monitor failed {}", e);
            }
            if let Err(e) = virtual_display::update_monitor_modes(index, &modes) {
                log::error!("Update monitor modes failed {}", e);
            }
            // 关键一步：IddCx 插屏只让系统"枚举"出这块屏，它的 CCD path 还是 inactive，
            // 没有 source mode 也没有坐标，因此 EnumDisplayDevices 拿不到（ACTIVE 过滤），
            // EnumDisplaySettingsEx(ENUM_CURRENT_SETTINGS) 也失败。
            // 必须显式把桌面扩展过去，它才真正成为一块可采集的显示器。
            // 这一步和 UU 远程 manual_virtual_display.cpp 的桌面重排等价。
            if let Err(e) = crate::platform::extend_desktop_to_all_displays() {
                log::error!("extend desktop to virtual display failed: {}", e);
            }
            Ok(())
        }
    }

    pub fn install_update_driver() -> ResultType<()> {
        VIRTUAL_DISPLAY_MANAGER
            .lock()
            .unwrap()
            .install_update_driver()
    }

    #[inline]
    fn get_device_names() -> Vec<String> {
        windows::get_device_names(Some(super::RUSTDESK_IDD_DEVICE_STRING))
    }

    pub fn plug_in_headless() -> ResultType<()> {
        let mut manager = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        manager.prepare_driver()?;
        let modes = [virtual_display::MonitorMode {
            width: 1920,
            height: 1080,
            sync: 60,
        }];
        let device_names = get_device_names().into_iter().collect();
        VirtualDisplayManager::plug_in_monitor(VIRTUAL_DISPLAY_INDEX_FOR_HEADLESS, &modes)?;
        let device_name = get_new_device_name(&device_names, 1920, 1080);
        manager.headless_index_name = Some((VIRTUAL_DISPLAY_INDEX_FOR_HEADLESS, device_name));
        Ok(())
    }

    pub fn plug_out_headless() -> bool {
        let mut manager = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        if let Some((index, _)) = manager.headless_index_name.take() {
            if let Err(e) = virtual_display::plug_out_monitor(index) {
                log::error!("Plug out monitor failed {}", e);
            }
            true
        } else {
            false
        }
    }

    /// 在插屏 + 扩展桌面之后，从显示器枚举里挑出"新出现的那块"。
    ///
    /// 正常情况下只多出 1 块，直接返回。若同时多出多块（例如机器上还装着别的虚拟显示器驱动，
    /// 扩展桌面把它们一并点亮了），按目标分辨率挑，避免把别的屏当成超级屏。
    fn get_new_device_name(
        device_names: &HashSet<String>,
        want_w: u32,
        want_h: u32,
    ) -> String {
        // IddCx 插屏到显示器真正带有效模式出现在 EnumDisplayDevices 里，实测要 0.3~4 秒
        // （首次运行还要装一次驱动，更慢）。原来只等 3×50ms，几乎必然拿不到名字。
        //
        // 另外不能假设"只多出 1 块"：装驱动 / 重新枚举时，系统可能同时冒出 2 个设备实例；
        // 机器上也可能装着别的虚拟显示器驱动（扩展桌面会把它们一并点亮）。
        // 所以这里按"分辨率对得上"来挑，只有在完全匹配不到时才退回"唯一新增"。
        for _ in 0..140 {
            let now: HashSet<String> = get_device_names().into_iter().collect();
            let diff: Vec<&String> = now.difference(&device_names).collect();
            if !diff.is_empty() {
                // 1) 分辨率精确匹配
                let mut matched: Vec<&String> = diff
                    .iter()
                    .filter(|n| {
                        crate::platform::current_resolution(n)
                            .map(|r| r.width as u32 == want_w && r.height as u32 == want_h)
                            .unwrap_or(false)
                    })
                    .cloned()
                    .collect();
                if matched.len() == 1 {
                    return matched.remove(0).clone();
                }
                if matched.len() > 1 {
                    // 同分辨率多块：取设备名序号最大的（最新创建的那块）
                    matched.sort_by_key(|n| {
                        n.trim_start_matches("\\\\.\\DISPLAY")
                            .parse::<u32>()
                            .unwrap_or(0)
                    });
                    let picked = matched.pop().unwrap().clone();
                    log::warn!(
                        "multiple new displays at {}x{}: {:?}, picked {}",
                        want_w,
                        want_h,
                        diff,
                        picked
                    );
                    return picked;
                }
                // 2) 只有一块新增：即使分辨率还没稳定也先返回（老行为）
                if diff.len() == 1 {
                    return diff[0].clone();
                }
            }
            std::thread::sleep(std::time::Duration::from_millis(50));
        }
        log::error!(
            "Failed to find new virtual display at {}x{} within 7s",
            want_w,
            want_h
        );
        "".to_string()
    }

    pub fn get_virtual_displays() -> Vec<u32> {
        VIRTUAL_DISPLAY_MANAGER
            .lock()
            .unwrap()
            .peer_index_name
            .keys()
            .cloned()
            .collect()
    }

    /// 返回虚拟显示器索引对应的设备名；未插屏或尚未探测到名字时返回 None。
    pub fn get_display_name(index: u32) -> Option<String> {
        VIRTUAL_DISPLAY_MANAGER
            .lock()
            .unwrap()
            .peer_index_name
            .get(&index)
            .cloned()
    }

    pub fn plug_in_index_modes(
        idx: u32,
        mut modes: Vec<virtual_display::MonitorMode>,
    ) -> ResultType<()> {
        // 注意：这里不能把 VIRTUAL_DISPLAY_MANAGER 的锁一直拿着。
        // get_new_device_name 最多轮询 7 秒，extend_desktop 还会重试约 2 秒，
        // 持锁期间 get_virtual_displays / get_platform_additions / plug_out 全部会被挡住，
        // 而 get_platform_additions 是 display_service 每秒都在调的路由。
        // 所以只在"读/写共享状态"的瞬间加锁。
        {
            let mut manager = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
            manager.prepare_driver()?;
            if manager.peer_index_name.contains_key(&idx) {
                return Ok(());
            }
        }

        let device_names = get_device_names().into_iter().collect();
        if modes.is_empty() {
            modes.push(virtual_display::MonitorMode {
                width: 1920,
                height: 1080,
                sync: 60,
            });
        }
        match VirtualDisplayManager::plug_in_monitor(idx, modes.as_slice()) {
            Ok(_) => {
                let device_name = get_new_device_name(
                    &device_names,
                    modes.first().map(|m| m.width).unwrap_or(0),
                    modes.first().map(|m| m.height).unwrap_or(0),
                );
                let mut final_name = device_name;
                if final_name.is_empty() {
                    // 插屏成功了但没在 3 秒内枚举到设备名：不要写入空串，
                    // 否则下次 toggle 会被 "contains_key" 判成已激活而永远不再重试。
                    // 很可能是装在原始 EDID 驱动（上限 2560x1440）上，请求了更大分辨率。
                    // 这里回退到 2560x1440 再试一次，保证老驱动也能出画面。
                    let (w, h) = modes.first().map(|m| (m.width, m.height)).unwrap_or((0, 0));
                    if w > 2560 || h > 1440 {
                        log::warn!(
                            "virtual display {} did not activate at {}x{}, retry at 2560x1440",
                            idx,
                            w,
                            h
                        );
                        let fallback = vec![virtual_display::MonitorMode {
                            width: 2560,
                            height: 1440,
                            sync: 60,
                        }];
                        if VirtualDisplayManager::plug_in_monitor(idx, fallback.as_slice()).is_ok() {
                            let n = get_new_device_name(&device_names, 2560, 1440);
                            if !n.is_empty() {
                                log::info!(
                                    "virtual display {} -> {} (fallback 2560x1440)",
                                    idx,
                                    n
                                );
                                final_name = n;
                            }
                        }
                    }
                }
                if final_name.is_empty() {
                    log::warn!("virtual display {} plugged in but device name not found", idx);
                } else {
                    log::info!("virtual display {} -> {}", idx, final_name);
                    // 和超级屏主路径一致：扩展桌面选哪个模式由系统决定，
                    // 请求尺寸的宽或高正好等于 EDID DTD 时会落到首选模式（3840x2160），
                    // 必须显式应用一次目标分辨率。这里不做回读重试（调用方是同步路径），
                    // 失败也继续，主路径后面还会再应用一次并校验。
                    let (want_w, want_h) = modes.first().map(|m| (m.width, m.height)).unwrap_or((0, 0));
                    if want_w > 0 && want_h > 0 {
                        let (w, h) = super::clamp_to_driver_limit(want_w, want_h);
                        // 同步路径，重试次数压到 2 轮，避免拖慢插屏
                        if let Err(e) =
                            crate::platform::apply_resolution_verified(&final_name, w as _, h as _, 2)
                        {
                            log::warn!("virtual display {} apply {}x{} failed: {}", idx, w, h, e);
                        }
                    }
                    VIRTUAL_DISPLAY_MANAGER
                        .lock()
                        .unwrap()
                        .peer_index_name
                        .insert(idx, final_name);
                }
            }
            Err(e) => {
                log::error!("Plug in monitor failed {}", e);
                // 不能吞掉错误：上层要靠这个错误决定是否降级到 Amyuni / 给客户端提示
                return Err(e);
            }
        }
        Ok(())
    }

    pub fn reset_all() -> ResultType<()> {
        if super::is_virtual_display_supported() {
            return Ok(());
        }

        if let Err(e) = plug_out_peer_request(&get_virtual_displays()) {
            log::error!("Failed to plug out virtual displays: {}", e);
        }
        let _ = plug_out_headless();
        Ok(())
    }

    pub fn plug_in_peer_request(
        modes: Vec<Vec<virtual_display::MonitorMode>>,
    ) -> ResultType<Vec<u32>> {
        let mut manager = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        manager.prepare_driver()?;

        let mut indices: Vec<u32> = Vec::new();
        for m in modes.iter() {
            for idx in VIRTUAL_DISPLAY_START_FOR_PEER..VIRTUAL_DISPLAY_MAX_COUNT {
                if !manager.peer_index_name.contains_key(&idx) {
                    let device_names = get_device_names().into_iter().collect();
                    match VirtualDisplayManager::plug_in_monitor(idx, m) {
                        Ok(_) => {
                            let want_w = m.first().map(|x| x.width).unwrap_or(0);
                            let want_h = m.first().map(|x| x.height).unwrap_or(0);
                            let device_name = get_new_device_name(
                                &device_names,
                                want_w,
                                want_h,
                            );
                            if !device_name.is_empty() {
                                // 和超级屏主路径一致：扩展桌面选哪个模式由系统决定，
                                // 请求尺寸的宽或高正好等于 EDID DTD 时会落到首选模式（3840x2160），
                                // 必须显式应用一次目标分辨率。
                                if want_w > 0 && want_h > 0 {
                                    let (w, h) = super::clamp_to_driver_limit(want_w, want_h);
                                    if let Err(e) = crate::platform::apply_resolution_verified(
                                        &device_name,
                                        w as _,
                                        h as _,
                                        2,
                                    ) {
                                        log::warn!(
                                            "virtual display {} apply {}x{} failed: {}",
                                            idx,
                                            w,
                                            h,
                                            e
                                        );
                                    }
                                }
                                manager.peer_index_name.insert(idx, device_name);
                            }
                            indices.push(idx);
                        }
                        Err(e) => {
                            log::error!("Plug in monitor failed {}", e);
                        }
                    }
                    break;
                }
            }
        }

        Ok(indices)
    }

    pub fn plug_out_peer_request(indices: &[u32]) -> ResultType<()> {
        let mut manager = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        let mut last_err: Option<hbb_common::anyhow::Error> = None;
        for idx in indices.iter() {
            // 注意：不能只在 peer_index_name.contains_key 时才拔。
            // 插屏成功但设备名没探测到时，peer_index_name 里就没有这个索引，
            // 老代码会直接跳过 → 客户端取消勾选后屏还在，看起来"取消不掉"。
            // 名字只用于定位采集源，拔屏本身按索引来，必须无条件执行。
            if let Err(e) = virtual_display::plug_out_monitor(*idx) {
                // 设备本来就不存在（比如已经随进程退出被回收）不算失败
                let msg = e.to_string();
                // 0x2   = 系统找不到指定的文件（设备已被回收）
                // 0x103 = 没有更多可用数据（接口枚举为空）
                if !msg.contains("not exists")
                    && !msg.contains("0x103")
                    && !msg.contains("0x2,")
                {
                    log::warn!("plug out monitor {} failed: {}", idx, msg);
                    last_err = Some(e);
                }
            }
            manager.peer_index_name.remove(idx);
        }
        match last_err {
            Some(e) => Err(e),
            None => Ok(()),
        }
    }

    pub fn is_virtual_display(name: &str) -> bool {
        let lock = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        if let Some((_, device_name)) = &lock.headless_index_name {
            if windows::is_device_name(device_name, name) {
                return true;
            }
        }
        for (_, v) in lock.peer_index_name.iter() {
            if windows::is_device_name(v, name) {
                return true;
            }
        }
        false
    }

    /// 直接问 OS（EnumDisplayDevices）这个名字是不是 IDD 虚拟屏，
    /// 即使虚拟屏是上一次进程建的也能认出来
    pub fn is_idd_display(name: &str) -> bool {
        for device_string in &[super::AMYUNI_IDD_DEVICE_STRING, super::RUSTDESK_IDD_DEVICE_STRING] {
            let idd_names = windows::get_device_names(Some(device_string));
            for idd_name in &idd_names {
                if windows::is_device_name(idd_name, name) {
                    return true;
                }
            }
        }
        false
    }

    fn change_resolution(index: u32, w: u32, h: u32) -> bool {
        // 和插屏路径一样必须先夹到驱动 EDID 上限内：
        // 客户端会话中改分辨率（change_display_resolution）也走这里，
        // 不夹的话超过上限时 update_monitor_modes 会返回成功但屏不切，静默失败。
        let (w, h) = super::clamp_to_driver_limit(w, h);
        let modes = [virtual_display::MonitorMode {
            width: w,
            height: h,
            sync: 60,
        }];
        match virtual_display::update_monitor_modes(index, &modes) {
            Ok(_) => true,
            Err(e) => {
                log::error!("Update monitor {} modes {:?} failed: {}", index, &modes, e);
                false
            }
        }
    }

    pub fn change_resolution_if_is_virtual_display(name: &str, w: u32, h: u32) -> Option<bool> {
        let lock = VIRTUAL_DISPLAY_MANAGER.lock().unwrap();
        if let Some((index, device_name)) = &lock.headless_index_name {
            if windows::is_device_name(device_name, name) {
                return Some(change_resolution(*index, w, h));
            }
        }

        for (k, v) in lock.peer_index_name.iter() {
            if windows::is_device_name(v, name) {
                return Some(change_resolution(*k, w, h));
            }
        }
        None
    }
}

pub mod amyuni_idd {
    use super::windows;
    use crate::platform::{reg_display_settings, win_device};
    use hbb_common::{bail, lazy_static, log, tokio::time::Instant, ResultType};
    use std::{
        ptr::null_mut,
        sync::{atomic, Arc, Mutex},
        time::Duration,
    };
    use winapi::{
        shared::{guiddef::GUID, winerror::ERROR_NO_MORE_ITEMS},
        um::shellapi::ShellExecuteA,
    };

    const INF_PATH: &str = r#"usbmmidd_v2\usbmmIdd.inf"#;
    const INTERFACE_GUID: GUID = GUID {
        Data1: 0xb5ffd75f,
        Data2: 0xda40,
        Data3: 0x4353,
        Data4: [0x8f, 0xf8, 0xb6, 0xda, 0xf6, 0xf1, 0xd8, 0xca],
    };
    const HARDWARE_ID: &str = "usbmmidd";
    const PLUG_MONITOR_IO_CONTROL_CDOE: u32 = 2307084;
    const INSTALLER_EXE_FILE: &str = "deviceinstaller64.exe";
    const DIAGNOSTIC_LOG_INTERVAL: Duration = Duration::from_secs(1);
    const PRIVACY_INITIALIZATION_TIMEOUT: Duration = Duration::from_secs(20);
    // First-install traces show resets after PnP is idle and the monitor is visible.
    // This quiet interval is an empirical margin, not an initialization-complete signal.
    const PRIVACY_DISPLAY_STABLE_FOR: Duration = Duration::from_secs(5);
    const PRIVACY_INITIALIZATION_POLL: Duration = Duration::from_millis(300);
    const PRIVACY_MONITOR_TIMEOUT: Duration = Duration::from_secs(6);
    const PRIVACY_MONITOR_INDEX: u32 = 0;
    // Accessed under PREPARATION_LOCK; failed first-install work must survive retries.
    static PRIVACY_INITIALIZATION_PENDING: atomic::AtomicBool = atomic::AtomicBool::new(false);

    lazy_static::lazy_static! {
        static ref LOCK: Arc<Mutex<()>> = Default::default();
        static ref LAST_PLUG_IN_HEADLESS_TIME: Arc<Mutex<Option<Instant>>> = Arc::new(Mutex::new(None));
    }
    const VIRTUAL_DISPLAY_MAX_COUNT: usize = 4;
    // The count of virtual displays plugged in.
    // This count is not accurate, because:
    // 1. The virtual display driver may also be controlled by other processes.
    // 2. RustDesk may crash and restart, but the virtual displays are kept.
    //
    // to-do: Maybe a better way is to add an option asking the user if plug out all virtual displays on disconnect.
    static VIRTUAL_DISPLAY_COUNT: atomic::AtomicUsize = atomic::AtomicUsize::new(0);

    fn get_deviceinstaller64_work_dir() -> ResultType<Option<Vec<u8>>> {
        let cur_exe = std::env::current_exe()?;
        let Some(cur_dir) = cur_exe.parent() else {
            bail!("Cannot get parent of current exe file.");
        };
        let work_dir = cur_dir.join("usbmmidd_v2");
        if !work_dir.exists() {
            return Ok(None);
        }
        let exe_path = work_dir.join(INSTALLER_EXE_FILE);
        if !exe_path.exists() {
            return Ok(None);
        }

        let Some(work_dir) = work_dir.to_str() else {
            bail!("Cannot convert work_dir to string.");
        };
        let mut work_dir2 = work_dir.as_bytes().to_vec();
        work_dir2.push(0);
        Ok(Some(work_dir2))
    }

    pub fn uninstall_driver() -> ResultType<()> {
        if let Ok(Some(work_dir)) = get_deviceinstaller64_work_dir() {
            if crate::platform::windows::is_x64() {
                log::info!("Uninstalling driver by deviceinstaller64.exe");
                install_if_x86_on_x64(&work_dir, "remove usbmmidd")?;
                // Sleep some time to wait for the driver to be uninstalled.
                std::thread::sleep(Duration::from_secs(2));
                return Ok(());
            }
        }

        log::info!("Uninstalling driver by SetupAPI");
        let mut reboot_required = false;
        let _ = unsafe { win_device::uninstall_driver(HARDWARE_ID, &mut reboot_required)? };
        Ok(())
    }

    // SetupDiCallClassInstaller() will always fail if current_exe() is built as x86 and running on x64.
    // So we need to call another x64 version exe to install and uninstall the driver.
    fn install_if_x86_on_x64(work_dir: &[u8], args: &str) -> ResultType<()> {
        const SW_HIDE: i32 = 0;
        let mut args = args.bytes().collect::<Vec<_>>();
        args.push(0);
        let mut exe_file = INSTALLER_EXE_FILE.bytes().collect::<Vec<_>>();
        exe_file.push(0);
        let hi = unsafe {
            ShellExecuteA(
                null_mut(),
                "open\0".as_ptr() as _,
                exe_file.as_ptr() as _,
                args.as_ptr() as _,
                work_dir.as_ptr() as _,
                SW_HIDE,
            ) as i32
        };
        if hi <= 32 {
            log::error!("Failed to run deviceinstaller: {}", hi);
            bail!("Failed to run deviceinstaller.")
        }
        Ok(())
    }

    // If the driver is installed by "deviceinstaller64.exe", the driver will be installed asynchronously.
    // The caller must wait some time before using the driver.
    // Returns whether this call started driver installation.
    fn check_install_driver(is_async: &mut bool) -> ResultType<bool> {
        let _l = LOCK.lock().unwrap();
        let drivers = windows::get_display_drivers();
        if drivers
            .iter()
            .any(|(s, c)| s == super::AMYUNI_IDD_DEVICE_STRING && *c == 0)
        {
            *is_async = false;
            return Ok(false);
        }

        if let Ok(Some(work_dir)) = get_deviceinstaller64_work_dir() {
            if crate::platform::windows::is_x64() {
                log::info!("Installing driver by deviceinstaller64.exe");
                install_if_x86_on_x64(&work_dir, "install usbmmidd.inf usbmmidd")?;
                *is_async = true;
                return Ok(true);
            }
        }

        let exe_file = std::env::current_exe()?;
        let Some(cur_dir) = exe_file.parent() else {
            bail!("Cannot get parent of current exe file");
        };
        let inf_path = cur_dir.join(INF_PATH);
        if !inf_path.exists() {
            bail!("Driver inf file not found.");
        }
        let inf_path = inf_path.to_string_lossy().to_string();

        log::info!("Installing driver by SetupAPI");
        let mut reboot_required = false;
        let _ =
            unsafe { win_device::install_driver(&inf_path, HARDWARE_ID, &mut reboot_required)? };
        *is_async = false;
        Ok(true)
    }

    pub fn reset_all() -> ResultType<()> {
        let _ = crate::privacy_mode::turn_off_privacy(0, None);
        let _ = plug_out_monitor(super::IDD_PLUG_OUT_ALL_INDEX, true, false);
        *LAST_PLUG_IN_HEADLESS_TIME.lock().unwrap() = None;
        Ok(())
    }

    #[inline]
    fn plug_monitor_(
        add: bool,
        wait_timeout: Option<Duration>,
    ) -> Result<(), win_device::DeviceError> {
        let cmd = if add { 0x10 } else { 0x00 };
        let cmd = [cmd, 0x00, 0x00, 0x00];
        let now = Instant::now();
        let c1 = get_monitor_count();
        unsafe {
            win_device::device_io_control(&INTERFACE_GUID, PLUG_MONITOR_IO_CONTROL_CDOE, &cmd, 0)?;
        }
        if let Some(wait_timeout) = wait_timeout {
            while now.elapsed() < wait_timeout {
                if get_monitor_count() != c1 {
                    break;
                }
                std::thread::sleep(Duration::from_millis(30));
            }
        }
        // No need to consider concurrency here.
        if add {
            // If the monitor is plugged in, increase the count.
            // Though there's already a check of `VIRTUAL_DISPLAY_MAX_COUNT`, it's still better to check here for double ensure.
            if VIRTUAL_DISPLAY_COUNT.load(atomic::Ordering::SeqCst) < VIRTUAL_DISPLAY_MAX_COUNT {
                VIRTUAL_DISPLAY_COUNT.fetch_add(1, atomic::Ordering::SeqCst);
            }
        } else {
            if VIRTUAL_DISPLAY_COUNT.load(atomic::Ordering::SeqCst) > 0 {
                VIRTUAL_DISPLAY_COUNT.fetch_sub(1, atomic::Ordering::SeqCst);
            }
        }
        Ok(())
    }

    // `std::thread::sleep()` with a timeout is acceptable here.
    // Because user can wait for a while to plug in a monitor.
    fn plug_in_monitor_(
        add: bool,
        is_driver_async_installed: bool,
        wait_timeout: Option<Duration>,
    ) -> ResultType<()> {
        let timeout = Duration::from_secs(3);
        let now = Instant::now();
        let reg_connectivity_old = reg_display_settings::read_reg_connectivity();
        loop {
            match plug_monitor_(add, wait_timeout) {
                Ok(_) => {
                    break;
                }
                Err(e) => {
                    if is_driver_async_installed {
                        if let win_device::DeviceError::WinApiLastErr(_, e2) = &e {
                            if e2.raw_os_error() == Some(ERROR_NO_MORE_ITEMS as _) {
                                if now.elapsed() < timeout {
                                    std::thread::sleep(Duration::from_millis(100));
                                    continue;
                                }
                            }
                        }
                    }
                    return Err(e.into());
                }
            }
        }
        // Workaround for the issue that we can't set the default the resolution.
        if let Ok(old_connectivity_old) = reg_connectivity_old {
            std::thread::spawn(move || {
                try_reset_resolution_on_first_plug_in(old_connectivity_old.len(), 1920, 1080);
            });
        }

        Ok(())
    }

    fn try_reset_resolution_on_first_plug_in(
        old_connectivity_len: usize,
        width: usize,
        height: usize,
    ) {
        for _ in 0..10 {
            std::thread::sleep(Duration::from_millis(300));
            if let Ok(reg_connectivity_new) = reg_display_settings::read_reg_connectivity() {
                if reg_connectivity_new.len() != old_connectivity_len {
                    for name in
                        windows::get_device_names(Some(super::AMYUNI_IDD_DEVICE_STRING)).iter()
                    {
                        crate::platform::change_resolution(&name, width, height).ok();
                    }
                    break;
                }
            }
        }
    }

    pub fn plug_in_headless() -> ResultType<()> {
        let mut tm = LAST_PLUG_IN_HEADLESS_TIME.lock().unwrap();
        if let Some(tm) = &mut *tm {
            if tm.elapsed() < Duration::from_secs(3) {
                bail!("Plugging in too frequently.");
            }
        }
        *tm = Some(Instant::now());
        drop(tm);

        let mut is_async = false;
        if let Err(e) = check_install_driver(&mut is_async) {
            log::error!("Failed to install driver: {}", e);
            bail!("Failed to install driver.");
        }

        plug_in_monitor_(true, is_async, Some(Duration::from_millis(3_000)))
    }

    pub fn plug_in_monitor() -> ResultType<()> {
        let mut is_async = false;
        if let Err(e) = check_install_driver(&mut is_async) {
            log::error!("Failed to install driver: {}", e);
            bail!("Failed to install driver.");
        }

        if get_monitor_count() == VIRTUAL_DISPLAY_MAX_COUNT {
            bail!("There are already {VIRTUAL_DISPLAY_MAX_COUNT} monitors plugged in.");
        }

        plug_in_monitor_(true, is_async, None)
    }

    fn privacy_initialization_capturer(reason: &str) -> ResultType<scrap::Capturer> {
        use scrap::TraitCapturer;

        let started = Instant::now();
        // DXGI allows one duplication per output per process. The video service
        // may already own the physical output; observe the monitor we just created.
        let display = scrap::Display::all()?
            .into_iter()
            .find(|display| is_my_display(&display.name()))
            .ok_or_else(|| {
                hbb_common::anyhow::anyhow!("No active Amyuni display during initialization.")
            })?;
        let display_name = display.name();
        let capturer = scrap::Capturer::new(display)?;
        hbb_common::throttled_log!(
            DIAGNOSTIC_LOG_INTERVAL,
            info,
            "First-use DXGI probe created: display={}, reason={}, elapsed={:?}, gdi={}, pixel_readback=false",
            display_name,
            reason,
            started.elapsed(),
            capturer.is_gdi()
        );
        Ok(capturer)
    }

    // Observe independently: session capture may fall back to GDI during initialization.
    fn wait_for_privacy_display_stability() -> ResultType<()> {
        use scrap::TraitCapturer;
        use std::io::ErrorKind;

        let started = Instant::now();
        let mut capturer = privacy_initialization_capturer("initial");
        let mut stable_since = Instant::now();
        while started.elapsed() < PRIVACY_INITIALIZATION_TIMEOUT {
            let capture = match capturer.as_mut() {
                Ok(capture) if !capture.is_gdi() => capture,
                _ => {
                    hbb_common::throttled_log!(
                        DIAGNOSTIC_LOG_INTERVAL, warn,
                        "Cannot observe DXGI initialization (GDI or error: {:?}); retrying within {:?} first-install wait",
                        capturer.as_ref().err(), PRIVACY_INITIALIZATION_TIMEOUT
                    );
                    drop(capturer);
                    std::thread::sleep(PRIVACY_INITIALIZATION_POLL);
                    capturer = privacy_initialization_capturer("retry");
                    stable_since = Instant::now();
                    continue;
                }
            };
            // A static desktop can time out without losing the duplication interface.
            match capture.probe_frame() {
                Ok(()) => {}
                Err(error) if error.kind() == ErrorKind::WouldBlock => {}
                Err(error) if error.kind() == ErrorKind::ConnectionReset => {
                    drop(capturer);
                    capturer = privacy_initialization_capturer("access_lost");
                    stable_since = Instant::now();
                }
                Err(error) => {
                    capturer = Err(error.into());
                    continue;
                }
            }
            if stable_since.elapsed() >= PRIVACY_DISPLAY_STABLE_FOR {
                hbb_common::throttled_log!(
                    DIAGNOSTIC_LOG_INTERVAL,
                    info,
                    "First-use display capture stable for {:?} after {:?}",
                    PRIVACY_DISPLAY_STABLE_FOR,
                    started.elapsed()
                );
                return Ok(());
            }
            std::thread::sleep(PRIVACY_INITIALIZATION_POLL);
        }
        privacy_display_stability_timeout(&capturer)
    }

    fn privacy_display_stability_timeout(capturer: &ResultType<scrap::Capturer>) -> ResultType<()> {
        use scrap::TraitCapturer;

        if matches!(capturer, Ok(capture) if !capture.is_gdi()) {
            bail!("Timed out waiting for display initialization to stabilize.");
        }
        // GDI cannot establish readiness; retain the full-wait fallback only at the deadline.
        hbb_common::throttled_log!(
            DIAGNOSTIC_LOG_INTERVAL, warn,
            "Cannot observe DXGI initialization (GDI or error: {:?}); proceeding after {:?} first-install wait",
            capturer.as_ref().err(), PRIVACY_INITIALIZATION_TIMEOUT
        );
        Ok(())
    }

    fn finish_privacy_initialization() -> ResultType<()> {
        if PRIVACY_INITIALIZATION_PENDING.load(atomic::Ordering::Relaxed) {
            wait_for_privacy_display_stability()?;
            // The full-wait fallback can finish after reset_all removed the output.
            if get_monitor_count() == 0 {
                bail!("No active virtual displays after privacy mode preparation.");
            }
            PRIVACY_INITIALIZATION_PENDING.store(false, atomic::Ordering::Relaxed);
        }
        Ok(())
    }

    fn lock_privacy_preparation<'a>(
        lock: &'a Mutex<()>,
        cancelled: impl Fn() -> bool,
    ) -> ResultType<std::sync::MutexGuard<'a, ()>> {
        // A cancelled first-install worker still finishes initialization. Let retries
        // wait for it, but release cancelled waiters without waiting for the lock.
        loop {
            if cancelled() {
                bail!("Privacy mode preparation cancelled.");
            }
            match lock.try_lock() {
                Ok(preparation) => return Ok(preparation),
                Err(std::sync::TryLockError::WouldBlock) => {
                    std::thread::sleep(PRIVACY_INITIALIZATION_POLL);
                }
                Err(error) => bail!("Privacy mode preparation is unavailable: {}", error),
            }
        }
    }

    fn cleanup_prepared_monitor() -> ResultType<()> {
        let monitor_count = get_monitor_count();
        if monitor_count == 0 {
            // The driver can create an inactive monitor that enumeration misses.
            // Undo its request directly; normal unplug may reject a physical-only layout.
            plug_monitor_(false, None)?;
            return Ok(());
        }
        // Keep single-monitor safety checks here because plug_out_monitor
        // discards driver errors in its bulk-removal loop.
        if VIRTUAL_DISPLAY_COUNT.load(atomic::Ordering::Relaxed) == 0 {
            bail!("The virtual display is managed by other processes.");
        }
        match windows::get_device_names(None).len() {
            0 => return Ok(()),
            1 => bail!("This only virtual display cannot be plugged out."),
            _ => {}
        }
        // Keep preparation serialized until removal is visible to the next attempt.
        plug_monitor_(false, Some(PRIVACY_MONITOR_TIMEOUT))?;
        if get_monitor_count() >= monitor_count {
            bail!("Virtual display count did not decrease after preparation cleanup.");
        }
        Ok(())
    }

    pub fn prepare_privacy_monitor(cancelled: impl Fn() -> bool) -> ResultType<Option<u32>> {
        static PREPARATION_LOCK: Mutex<()> = Mutex::new(());
        let _preparation = lock_privacy_preparation(&PREPARATION_LOCK, &cancelled)?;
        if cancelled() {
            bail!("Privacy mode preparation cancelled.");
        }
        if get_monitor_count() > 0 {
            finish_privacy_initialization()?;
            return Ok(None);
        }
        if windows::get_device_names(None).is_empty() {
            bail!(crate::privacy_mode::NO_PHYSICAL_DISPLAYS);
        }
        let mut is_async = false;
        if check_install_driver(&mut is_async)? {
            PRIVACY_INITIALIZATION_PENDING.store(true, atomic::Ordering::Relaxed);
        }
        if get_monitor_count() == VIRTUAL_DISPLAY_MAX_COUNT {
            bail!("There are already {VIRTUAL_DISPLAY_MAX_COUNT} monitors plugged in.");
        }
        plug_in_monitor_(true, is_async, Some(PRIVACY_MONITOR_TIMEOUT))?;
        // Complete observation even if cancelled, so a retry can reuse the result.
        if let Err(error) = finish_privacy_initialization() {
            let cleanup = cleanup_prepared_monitor();
            hbb_common::throttled_log!(
                DIAGNOSTIC_LOG_INTERVAL,
                error,
                "First-use display initialization failed: {}; cleanup: {:?}",
                error,
                cleanup
            );
            return Err(error);
        }
        if cancelled() {
            cleanup_prepared_monitor()?;
            bail!("Privacy mode preparation cancelled.");
        }
        if get_monitor_count() == 0 {
            if let Err(error) = cleanup_prepared_monitor() {
                bail!(
                    "No active virtual displays; preparation cleanup failed: {}",
                    error
                );
            }
            bail!("No active virtual displays after privacy mode preparation.");
        }
        Ok(Some(PRIVACY_MONITOR_INDEX))
    }

    // `index` the display index to plug out. -1 means plug out all.
    // `force_all` is used to forcibly plug out all virtual displays.
    // `force_one` is used to forcibly plug out one virtual display managed by other processes
    //             if there're no virtual displays managed by RustDesk.
    pub fn plug_out_monitor(index: i32, force_all: bool, force_one: bool) -> ResultType<()> {
        let plug_out_all = index == super::IDD_PLUG_OUT_ALL_INDEX;
        // If `plug_out_all and force_all` is true, forcibly plug out all virtual displays.
        // Though the driver may be controlled by other processes,
        // we still forcibly plug out all virtual displays.
        //
        // 1. RustDesk plug in 2 virtual displays. (RustDesk)
        // 2. Other process plug out all virtual displays. (User manually)
        // 3. Other process plug in 1 virtual display. (User manually)
        // 4. RustDesk plug out all virtual displays in this call. (RustDesk disconnect)
        //
        // This is not a normal scenario, RustDesk will plug out virtual display unexpectedly.
        let mut plug_in_count = VIRTUAL_DISPLAY_COUNT.load(atomic::Ordering::Relaxed);
        let amyuni_count = get_monitor_count();
        if !plug_out_all {
            if plug_in_count == 0 && amyuni_count > 0 {
                if force_one {
                    plug_in_count = 1;
                } else {
                    bail!("The virtual display is managed by other processes.");
                }
            }
        } else {
            // Ignore the message if trying to plug out all virtual displays.
        }

        let all_count = windows::get_device_names(None).len();
        let mut to_plug_out_count = match all_count {
            0 => return Ok(()),
            1 => {
                if plug_in_count == 0 {
                    bail!("No virtual displays to plug out.")
                } else {
                    if force_all {
                        1
                    } else {
                        bail!("This only virtual display cannot be plugged out.")
                    }
                }
            }
            _ => {
                if all_count == plug_in_count {
                    if force_all {
                        all_count
                    } else {
                        all_count - 1
                    }
                } else {
                    plug_in_count
                }
            }
        };
        if to_plug_out_count != 0 && !plug_out_all {
            to_plug_out_count = 1;
        }

        for _i in 0..to_plug_out_count {
            let _ = plug_monitor_(false, None);
        }
        Ok(())
    }

    fn should_unplug_privacy_monitor(name: &str, active: &[String]) -> ResultType<bool> {
        let found = active
            .iter()
            .any(|device| windows::is_device_name(device, name));
        // The Amyuni unplug request takes no monitor identifier.
        if found && active.len() > 1 {
            bail!("Cannot select {name} among multiple active Amyuni displays");
        }
        Ok(found)
    }

    pub(crate) fn recover_privacy_monitor(name: &str) -> ResultType<()> {
        let active = windows::get_device_names(Some(super::AMYUNI_IDD_DEVICE_STRING));
        if !should_unplug_privacy_monitor(name, &active)? {
            return Ok(());
        }
        plug_monitor_(false, Some(PRIVACY_MONITOR_TIMEOUT))?;
        if is_my_display(name) {
            bail!("Privacy mode display {name} is still attached");
        }
        Ok(())
    }

    #[inline]
    pub fn get_monitor_count() -> usize {
        windows::get_device_names(Some(super::AMYUNI_IDD_DEVICE_STRING)).len()
    }

    #[inline]
    pub fn is_my_display(name: &str) -> bool {
        windows::get_device_names(Some(super::AMYUNI_IDD_DEVICE_STRING))
            .iter()
            .any(|s| windows::is_device_name(s, name))
    }

    /// 取最近插上的 Amyuni 虚拟屏设备名。
    /// Amyuni 不跟踪索引，降级路径下只能取枚举列表里的最后一个。
    pub fn get_display_name(_index: u32) -> Option<String> {
        windows::get_device_names(Some(super::AMYUNI_IDD_DEVICE_STRING)).pop()
    }
}

mod windows {
    use std::ptr::null_mut;
    use winapi::{
        shared::{
            devguid::GUID_DEVCLASS_DISPLAY,
            minwindef::{DWORD, FALSE},
            ntdef::ULONG,
        },
        um::{
            cfgmgr32::{CM_Get_DevNode_Status, CR_SUCCESS},
            cguid::GUID_NULL,
            setupapi::{
                SetupDiEnumDeviceInfo, SetupDiGetClassDevsW, SetupDiGetDeviceRegistryPropertyW,
                SP_DEVINFO_DATA,
            },
            wingdi::{
                DEVMODEW, DISPLAY_DEVICEW, DISPLAY_DEVICE_ACTIVE, DISPLAY_DEVICE_MIRRORING_DRIVER,
            },
            winnt::HANDLE,
            winuser::{EnumDisplayDevicesW, EnumDisplaySettingsExW, ENUM_CURRENT_SETTINGS},
        },
    };

    const DIGCF_PRESENT: DWORD = 0x00000002;
    const SPDRP_DEVICEDESC: DWORD = 0x00000000;
    const INVALID_HANDLE_VALUE: HANDLE = -1isize as HANDLE;

    #[inline]
    pub(super) fn is_device_name(device_name: &str, name: &str) -> bool {
        if name.len() == device_name.len() {
            name == device_name
        } else if name.len() > device_name.len() {
            false
        } else {
            &device_name[..name.len()] == name && device_name.as_bytes()[name.len() as usize] == 0
        }
    }

    pub(super) fn get_device_names(device_string: Option<&str>) -> Vec<String> {
        let mut device_names = Vec::new();
        let mut dd: DISPLAY_DEVICEW = unsafe { std::mem::zeroed() };
        dd.cb = std::mem::size_of::<DISPLAY_DEVICEW>() as DWORD;
        let mut i_dev_num = 0;
        loop {
            let result = unsafe { EnumDisplayDevicesW(null_mut(), i_dev_num, &mut dd, 0) };
            if result == 0 {
                break;
            }
            i_dev_num += 1;

            if 0 == (dd.StateFlags & DISPLAY_DEVICE_ACTIVE)
                || (dd.StateFlags & DISPLAY_DEVICE_MIRRORING_DRIVER) > 0
            {
                continue;
            }

            let mut dm: DEVMODEW = unsafe { std::mem::zeroed() };
            dm.dmSize = std::mem::size_of::<DEVMODEW>() as _;
            dm.dmDriverExtra = 0;
            let ok = unsafe {
                EnumDisplaySettingsExW(
                    dd.DeviceName.as_ptr(),
                    ENUM_CURRENT_SETTINGS,
                    &mut dm as _,
                    0,
                )
            };
            if ok == FALSE {
                continue;
            }
            if dm.dmPelsHeight == 0 || dm.dmPelsWidth == 0 {
                continue;
            }

            // 注意：DeviceName / DeviceString 是定长 u16 数组，直接 String::from_utf16 会把
            // 末尾的一串 0 也解码进来（得到 "\\.\DISPLAY169\0\0\0..."）。
            // 超级屏要靠这个名字去 display_service 的列表里做 `d.name() == name` 精确匹配，
            // 带 NUL 就永远匹配不上，所以这里按第一个 NUL 截断。
            let name_len = dd
                .DeviceName
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(dd.DeviceName.len());
            let str_len = dd
                .DeviceString
                .iter()
                .position(|&c| c == 0)
                .unwrap_or(dd.DeviceString.len());
            if let (Ok(device_name), Ok(ds)) = (
                String::from_utf16(&dd.DeviceName[..name_len]),
                String::from_utf16(&dd.DeviceString[..str_len]),
            ) {
                if let Some(s) = device_string {
                    // 常量 RUSTDESK_IDD_DEVICE_STRING 末尾带 '\0'（C 字符串习惯），
                    // 而这里 ds 已经按第一个 NUL 截断过了，所以要先去掉 s 末尾的 NUL 再比较。
                    // 老代码没截断 ds，靠 ds 自己也带一串 NUL 才"碰巧"匹配上。
                    let s = s.trim_end_matches('\0');
                    if ds.starts_with(s) {
                        device_names.push(device_name);
                    }
                } else {
                    device_names.push(device_name);
                }
            }
        }
        device_names
    }

    pub(super) fn get_display_drivers() -> Vec<(String, u32)> {
        let mut display_drivers: Vec<(String, u32)> = Vec::new();

        let device_info_set = unsafe {
            SetupDiGetClassDevsW(
                &GUID_DEVCLASS_DISPLAY,
                null_mut(),
                null_mut(),
                DIGCF_PRESENT,
            )
        };

        if device_info_set == INVALID_HANDLE_VALUE {
            println!(
                "Failed to get device information set. Error: {}",
                std::io::Error::last_os_error()
            );
            return display_drivers;
        }

        let mut device_info_data = SP_DEVINFO_DATA {
            cbSize: std::mem::size_of::<SP_DEVINFO_DATA>() as u32,
            ClassGuid: GUID_NULL,
            DevInst: 0,
            Reserved: 0,
        };

        let mut device_index = 0;
        loop {
            let result = unsafe {
                SetupDiEnumDeviceInfo(device_info_set, device_index, &mut device_info_data)
            };
            if result == 0 {
                break;
            }

            let mut data_type: DWORD = 0;
            let mut required_size: DWORD = 0;

            // Get the required buffer size for the driver description
            let mut buffer;
            unsafe {
                SetupDiGetDeviceRegistryPropertyW(
                    device_info_set,
                    &mut device_info_data,
                    SPDRP_DEVICEDESC,
                    &mut data_type,
                    null_mut(),
                    0,
                    &mut required_size,
                );

                buffer = vec![0; required_size as usize / 2];
                SetupDiGetDeviceRegistryPropertyW(
                    device_info_set,
                    &mut device_info_data,
                    SPDRP_DEVICEDESC,
                    &mut data_type,
                    buffer.as_mut_ptr() as *mut u8,
                    required_size,
                    null_mut(),
                );
            }

            let Ok(driver_description) = String::from_utf16(&buffer) else {
                println!("Failed to convert driver description to string");
                device_index += 1;
                continue;
            };

            let mut status: ULONG = 0;
            let mut problem_number: ULONG = 0;
            // Get the device status and problem number
            let config_ret = unsafe {
                CM_Get_DevNode_Status(
                    &mut status,
                    &mut problem_number,
                    device_info_data.DevInst,
                    0,
                )
            };
            if config_ret != CR_SUCCESS {
                println!(
                    "Failed to get device status. Error: {}",
                    std::io::Error::last_os_error()
                );
                device_index += 1;
                continue;
            }
            display_drivers.push((driver_description, problem_number));
            device_index += 1;
        }

        display_drivers
    }
}
