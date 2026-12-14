use crate::{common::do_check_software_update, hbbs_http::create_http_client_with_url};
use base::config::keys;
use hbb_common::{anyhow, bail, config, log, ResultType};
use std::{
    io::Write,
    path::PathBuf,
    sync::{
        atomic::{AtomicUsize, Ordering},
        mpsc::{channel, Receiver, Sender},
        Mutex,
    },
    time::{Duration, Instant},
};

enum UpdateMsg {
    CheckUpdate,
    Exit,
}

lazy_static::lazy_static! {
    static ref TX_MSG : Mutex<Sender<UpdateMsg>> = Mutex::new(start_auto_update_check());
}

static CONTROLLING_SESSION_COUNT: AtomicUsize = AtomicUsize::new(0);

const DUR_ONE_DAY: Duration = Duration::from_secs(60 * 60 * 24);

pub fn update_controlling_session_count(count: usize) {
    CONTROLLING_SESSION_COUNT.store(count, Ordering::SeqCst);
}

#[allow(dead_code)]
pub fn start_auto_update() {
    let _sender = TX_MSG.lock().unwrap();
}

#[allow(dead_code)]
pub fn manually_check_update() -> ResultType<()> {
    let sender = TX_MSG.lock().unwrap();
    sender.send(UpdateMsg::CheckUpdate)?;
    Ok(())
}

#[allow(dead_code)]
pub fn stop_auto_update() {
    let sender = TX_MSG.lock().unwrap();
    sender.send(UpdateMsg::Exit).unwrap_or_default();
}

#[inline]
fn has_no_active_conns() -> bool {
    let conns = crate::Connection::alive_conns();
    conns.is_empty() && has_no_controlling_conns()
}

#[cfg(any(not(target_os = "windows"), feature = "flutter"))]
fn has_no_controlling_conns() -> bool {
    CONTROLLING_SESSION_COUNT.load(Ordering::SeqCst) == 0
}

#[cfg(not(any(not(target_os = "windows"), feature = "flutter")))]
fn has_no_controlling_conns() -> bool {
    let app_exe = format!("{}.exe", crate::get_app_name().to_lowercase());
    for arg in [
        "--connect",
        "--play",
        "--file-transfer",
        "--view-camera",
        "--port-forward",
        "--rdp",
    ] {
        if !crate::platform::get_pids_of_process_with_first_arg(&app_exe, arg).is_empty() {
            return false;
        }
    }
    true
}

fn start_auto_update_check() -> Sender<UpdateMsg> {
    let (tx, rx) = channel();
    std::thread::spawn(move || start_auto_update_check_(rx));
    return tx;
}

fn start_auto_update_check_(rx_msg: Receiver<UpdateMsg>) {
    std::thread::sleep(Duration::from_secs(30));
    if let Err(e) = check_update(false) {
        log::error!("Error checking for updates: {}", e);
    }

    const MIN_INTERVAL: Duration = Duration::from_secs(60 * 10);
    const RETRY_INTERVAL: Duration = Duration::from_secs(60 * 30);
    let mut last_check_time = Instant::now();
    let mut check_interval = DUR_ONE_DAY;
    loop {
        let recv_res = rx_msg.recv_timeout(check_interval);
        match &recv_res {
            Ok(UpdateMsg::CheckUpdate) | Err(_) => {
                if last_check_time.elapsed() < MIN_INTERVAL {
                    // log::debug!("Update check skipped due to minimum interval.");
                    continue;
                }
                // Don't check update if there are alive connections.
                if !has_no_active_conns() {
                    check_interval = RETRY_INTERVAL;
                    continue;
                }
                if let Err(e) = check_update(matches!(recv_res, Ok(UpdateMsg::CheckUpdate))) {
                    log::error!("Error checking for updates: {}", e);
                    check_interval = RETRY_INTERVAL;
                } else {
                    last_check_time = Instant::now();
                    check_interval = DUR_ONE_DAY;
                }
            }
            Ok(UpdateMsg::Exit) => break,
        }
    }
}

fn check_update(manually: bool) -> ResultType<()> {
    #[cfg(target_os = "windows")]
    let is_msi = crate::platform::is_msi_installed()?;
    if !(manually || config::Config::get_bool_option(keys::OPTION_ALLOW_AUTO_UPDATE)) {
        return Ok(());
    }
    if do_check_software_update().is_err() {
        // ignore
        return Ok(());
    }

    let update_url = crate::common::SOFTWARE_UPDATE_URL.lock().unwrap().clone();
    if update_url.is_empty() {
        log::debug!("No update available.");
    } else {
        let download_url = update_url.replace("tag", "download");
        // tag 是 v1.0.1，资产名不带 v；不剥前缀的话下载地址会 404
        let version = download_url
            .split('/')
            .last()
            .unwrap_or_default()
            .trim_start_matches('v')
            .to_string();
        #[cfg(target_os = "windows")]
        let download_url = if cfg!(feature = "flutter") {
            // 前缀必须是 fulldesk-，和 CI 产物命名一致
            format!(
                "{}/fulldesk-{}-x86_64.{}",
                download_url,
                version,
                if is_msi { "msi" } else { "exe" }
            )
        } else {
            format!("{}/fulldesk-{}-x86-sciter.exe", download_url, version)
        };
        log::debug!("New version available: {}", &version);
        let Some(file_path) = get_download_file_from_url(&download_url) else {
            bail!("Failed to get the file path from the URL: {}", download_url);
        };
        // 下载也要支持镜像：检测能过但下载连不上 GitHub 一样白搭。
        // 候选顺序和 common::update_source_urls 保持一致。
        let candidates = download_url_candidates(&download_url);
        let mut is_file_exists = false;
        let mut last_err: Option<anyhow::Error> = None;
        for url in candidates.iter() {
            let client = create_http_client_with_url(url);
            // 已有同尺寸文件就跳过下载
            if file_path.exists() {
                let file_size = std::fs::metadata(&file_path)?.len();
                if let Ok(response) = client.head(url).send() {
                    let total_size = response
                        .headers()
                        .get(reqwest::header::CONTENT_LENGTH)
                        .and_then(|v| v.to_str().ok())
                        .and_then(|v| v.parse::<u64>().ok());
                    if Some(file_size) == total_size {
                        is_file_exists = true;
                        break;
                    }
                }
                std::fs::remove_file(&file_path).ok();
            }
            match client.get(url).send() {
                Ok(response) if response.status().is_success() => {
                    match response.bytes() {
                        Ok(data) => {
                            let mut file = std::fs::File::create(&file_path)?;
                            file.write_all(&data)?;
                            log::info!("downloaded update from {}", url);
                            last_err = None;
                            break;
                        }
                        Err(e) => {
                            log::warn!("read body from {} failed: {}", url, e);
                            last_err = Some(e.into());
                        }
                    }
                }
                Ok(response) => {
                    log::warn!("download from {} failed: {}", url, response.status());
                    last_err = Some(anyhow::anyhow!("HTTP {}", response.status()));
                }
                Err(e) => {
                    log::warn!("download from {} failed: {}", url, e);
                    last_err = Some(e.into());
                }
            }
        }
        if !is_file_exists {
            if let Some(e) = last_err {
                bail!("all download sources failed, last: {}", e);
            }
        }
        // We have checked if the `conns` is empty before, but we need to check again.
        // No need to care about the downloaded file here, because it's rare case that the `conns` are empty
        // before the download, but not empty after the download.
        if has_no_active_conns() {
            #[cfg(target_os = "windows")]
            update_new_version(is_msi, &version, &file_path);
        }
    }
    Ok(())
}

#[cfg(target_os = "windows")]
fn update_new_version(is_msi: bool, version: &str, file_path: &PathBuf) {
    log::debug!(
        "New version is downloaded, update begin, is msi: {is_msi}, version: {version}, file: {:?}",
        file_path.to_str()
    );
    if let Some(p) = file_path.to_str() {
        if let Some(session_id) = crate::platform::get_current_process_session_id() {
            if is_msi {
                // 1.5.5 的 update_me_msi 多了 expected_sha256 参数（安装前校验），
                // 这里没有远端签名摘要，就用刚下载到本地的文件自己算一份
                let expected_sha256 = match std::fs::File::open(p) {
                    Ok(mut f) => match crate::update_hash::sha256_reader_hex(&mut f) {
                        Ok(v) => v,
                        Err(e) => {
                            log::error!("Failed to hash downloaded msi {}: {}", p, e);
                            return;
                        }
                    },
                    Err(e) => {
                        log::error!("Failed to open downloaded msi {}: {}", p, e);
                        return;
                    }
                };
                match crate::platform::update_me_msi(p, &expected_sha256, true) {
                    Ok(_) => {
                        log::debug!("New version \"{}\" updated.", version);
                    }
                    Err(e) => {
                        log::error!(
                            "Failed to install the new msi version  \"{}\": {}",
                            version,
                            e
                        );
                    }
                }
            } else {
                match crate::platform::launch_privileged_process(
                    session_id,
                    &format!("{} --update", p),
                ) {
                    Ok(h) => {
                        if h.is_null() {
                            log::error!("Failed to update to the new version: {}", version);
                        }
                    }
                    Err(e) => {
                        log::error!("Failed to run the new version: {}", e);
                    }
                }
            }
        } else {
            log::error!(
                "Failed to get the current process session id, Error {}",
                std::io::Error::last_os_error()
            );
        }
    } else {
        // unreachable!()
        log::error!(
            "Failed to convert the file path to string: {}",
            file_path.display()
        );
    }
}

pub fn get_download_file_from_url(url: &str) -> Option<PathBuf> {
    let filename = url.split('/').last()?;
    Some(std::env::temp_dir().join(filename))
}

/// 给出下载地址的候选列表（GitHub 直连 + 各镜像）。
///
/// auto 模式下优先用更新检查测速胜出的镜像，其次直连，再兜底其它镜像。
/// 反代只是把 github.com 前缀换成镜像域名，路径原样保留。
pub(crate) fn download_url_candidates(url: &str) -> Vec<String> {
    use hbb_common::config::LocalConfig;
    let mut out = Vec::new();
    // 与 common::update_source_candidates 的镜像选择保持一致
    let source = LocalConfig::get_option(crate::common::OPTION_UPDATE_SOURCE);
    if source == "github" {
        return vec![url.to_string()];
    }
    if let Some(prefix) = crate::common::update_mirror_prefix(&source) {
        // 用户指定了单一镜像，只试它
        if url.contains("github.com") {
            out.push(format!("{}{}", prefix, url));
        } else {
            out.push(url.to_string());
        }
        return out;
    }
    // auto：测速胜出的镜像排最前，然后直连，最后兜底其它镜像
    if let Some(pref) = crate::common::preferred_update_prefix() {
        out.push(format!("{}{}", pref, url));
    }
    out.push(url.to_string());
    for (_, p) in crate::common::UPDATE_MIRRORS {
        let cand = format!("{}{}", p, url);
        if !out.contains(&cand) {
            out.push(cand);
        }
    }
    out
}
