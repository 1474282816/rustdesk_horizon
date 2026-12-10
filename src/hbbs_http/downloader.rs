use super::create_http_client_async_with_url;
use hbb_common::{
    anyhow, bail,
    lazy_static::lazy_static,
    log,
    tokio::{
        self,
        fs::File,
        io::AsyncWriteExt,
        sync::mpsc::{unbounded_channel, UnboundedReceiver, UnboundedSender},
        time::timeout,
    },
    ResultType,
};
use serde_derive::Serialize;
use std::{collections::HashMap, path::PathBuf, sync::Mutex, time::Duration};

/// 单个数据分块最长等待时间。
///
/// 为什么需要：连接建立成功但服务器不给数据时，`response.chunk()` 会一直挂起，
/// 下载条就永远停在原地、也没有报错。超时后换下一个源要比无限等更有用。
const CHUNK_STALL_TIMEOUT: Duration = Duration::from_secs(20);

lazy_static! {
    static ref DOWNLOADERS: Mutex<HashMap<String, Downloader>> = Default::default();
}

/// This struct is used to return the download data to the caller.
/// The caller should check if the file is downloaded successfully and remove the job from the map.
/// If the file is not downloaded successfully, the `data` field will be empty.
/// If the file is downloaded successfully, the `data` field will contain the downloaded data if `path` is None.
#[derive(Serialize, Debug)]
pub struct DownloadData {
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub data: Vec<u8>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub path: Option<PathBuf>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub total_size: Option<u64>,
    pub downloaded_size: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

struct Downloader {
    data: Vec<u8>,
    path: Option<PathBuf>,
    // Some file may be empty, so we use Option<u64> to indicate if the size is known
    total_size: Option<u64>,
    downloaded_size: u64,
    error: Option<String>,
    finished: bool,
    tx_cancel: UnboundedSender<()>,
}

/// 支持多下载源依次回退的版本。
///
/// 为什么需要：GitHub 直连在国内经常「HEAD 通、下载断」——
/// 握手和 Content-Length 都能拿到，真正传数据时几十 KB 后被掐。
/// 单源下载就会永远卡在零点几、也不报错。这里按顺序试每个候选地址，
/// 前一个中途失败就清空进度、从头走下一个。
///
/// 返回的 id 固定取第一个 url（也就是 release 页那个规范地址），
/// UI 侧按这个 id 轮询 `download-data-<id>`，切换镜像不影响 key。
pub fn download_file_with_candidates(
    urls: Vec<String>,
    path: Option<PathBuf>,
    auto_del_dur: Option<Duration>,
) -> ResultType<String> {
    let Some(id) = urls.first().cloned() else {
        bail!("empty download url list");
    };
    let id = id;
    if DOWNLOADERS.lock().unwrap().contains_key(&id) {
        return Ok(id);
    }

    if let Some(path) = path.as_ref() {
        if path.exists() {
            bail!("File {} already exists", path.display());
        }
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)?;
        }
    }
    let (tx, rx) = unbounded_channel();
    let downloader = Downloader {
        data: Vec::new(),
        path: path.clone(),
        total_size: None,
        downloaded_size: 0,
        error: None,
        tx_cancel: tx,
        finished: false,
    };
    let mut downloaders = DOWNLOADERS.lock().unwrap();
    downloaders.insert(id.clone(), downloader);

    let id2 = id.clone();
    std::thread::spawn(
        move || match do_download(&id2, urls, path, auto_del_dur, rx) {
            Ok(is_all_downloaded) => {
                let mut downloaded_size = 0;
                let mut total_size = 0;
                DOWNLOADERS.lock().unwrap().get_mut(&id2).map(|downloader| {
                    downloaded_size = downloader.downloaded_size;
                    total_size = downloader.total_size.unwrap_or(0);
                });
                log::info!(
                    "Download {} end, {}/{}, {:.2} %",
                    &id2,
                    downloaded_size,
                    total_size,
                    if total_size == 0 {
                        0.0
                    } else {
                        downloaded_size as f64 / total_size as f64 * 100.0
                    }
                );

                let is_canceled = !is_all_downloaded;
                if is_canceled {
                    if let Some(downloader) = DOWNLOADERS.lock().unwrap().remove(&id2) {
                        if let Some(p) = downloader.path {
                            if p.exists() {
                                std::fs::remove_file(p).ok();
                            }
                        }
                    }
                }
            }
            Err(e) => {
                let err = e.to_string();
                log::error!("Download {}, failed: {}", &id2, &err);
                DOWNLOADERS.lock().unwrap().get_mut(&id2).map(|downloader| {
                    downloader.error = Some(err);
                });
            }
        },
    );

    Ok(id)
}

#[tokio::main(flavor = "current_thread")]
async fn do_download(
    id: &str,
    urls: Vec<String>,
    path: Option<PathBuf>,
    auto_del_dur: Option<Duration>,
    mut rx_cancel: UnboundedReceiver<()>,
) -> ResultType<bool> {
    let mut last_err: Option<hbb_common::anyhow::Error> = None;
    for (idx, url) in urls.iter().enumerate() {
        if idx > 0 {
            // 换源：把进度清零，UI 上会看到进度条从头开始，而不是卡在旧百分比
            log::info!("Download {} retry with mirror: {}", id, url);
            if let Some(d) = DOWNLOADERS.lock().unwrap().get_mut(id) {
                d.downloaded_size = 0;
                d.total_size = None;
                d.data.clear();
            }
            if let Some(p) = path.as_ref() {
                std::fs::remove_file(p).ok();
            }
        }
        match download_from_one_source(id, url, path.clone(), &mut rx_cancel).await {
            Ok(Some(is_all_downloaded)) => {
                // 成功下完或被用户取消，都直接结束，不再试后面的源
                finish_download(id, is_all_downloaded, auto_del_dur);
                return Ok(is_all_downloaded);
            }
            Ok(None) => {
                // 用户取消
                finish_download(id, false, auto_del_dur);
                return Ok(false);
            }
            Err(e) => {
                log::warn!("Download {} from {} failed: {}", id, url, e);
                last_err = Some(e);
            }
        }
    }

    finish_download(id, false, auto_del_dur);
    match last_err {
        Some(e) => Err(e),
        None => bail!("all download sources failed"),
    }
}

/// 从单个源下载。
///
/// 返回 `Ok(Some(is_all_downloaded))` 表示这个源走完了（正常下完或用户取消），
/// 返回 `Ok(None)` 表示用户取消，返回 `Err` 表示这个源不可用、应该换下一个。
async fn download_from_one_source(
    id: &str,
    url: &str,
    path: Option<PathBuf>,
    rx_cancel: &mut UnboundedReceiver<()>,
) -> ResultType<Option<bool>> {
    let client = create_http_client_async_with_url(url).await;

    // HEAD 拿总大小。拿不到就直接换源：没有 total_size 进度条算不出百分比，
    // 只会一直显示 0，用户看到的就是「不动」。
    let total_size = tokio::select! {
        _ = rx_cancel.recv() => return Ok(None),
        head_resp = client.head(url).send() => {
            let resp = head_resp?;
            if !resp.status().is_success() {
                bail!("HEAD {} returned {}", url, resp.status());
            }
            resp.headers()
                .get(reqwest::header::CONTENT_LENGTH)
                .and_then(|v| v.to_str().ok())
                .and_then(|v| v.parse::<u64>().ok())
                .ok_or_else(|| anyhow::anyhow!("Failed to get content length from {}", url))?
        }
    };
    if let Some(d) = DOWNLOADERS.lock().unwrap().get_mut(id) {
        d.total_size = Some(total_size);
    }

    let mut response;
    tokio::select! {
        _ = rx_cancel.recv() => return Ok(None),
        resp = client.get(url).send() => {
            response = resp?;
        }
    }
    if !response.status().is_success() {
        bail!("GET {} returned {}", url, response.status());
    }

    let mut dest: Option<File> = None;
    if let Some(p) = path {
        dest = Some(File::create(p).await?);
    }

    loop {
        tokio::select! {
            _ = rx_cancel.recv() => {
                return Ok(None);
            }
            chunk = timeout(CHUNK_STALL_TIMEOUT, response.chunk()) => {
                let chunk = match chunk {
                    // 连接活着但 20 秒不给数据，当作这个源废了，交给上层换源
                    Err(_) => bail!("no data for {:?} from {}", CHUNK_STALL_TIMEOUT, url),
                    Ok(chunk) => chunk,
                };
                match chunk {
                    Ok(Some(chunk)) => {
                        match dest {
                            Some(ref mut f) => {
                                f.write_all(&chunk).await?;
                                f.flush().await?;
                                DOWNLOADERS.lock().unwrap().get_mut(id).map(|downloader| {
                                    downloader.downloaded_size += chunk.len() as u64;
                                });
                            }
                            None => {
                                DOWNLOADERS.lock().unwrap().get_mut(id).map(|downloader| {
                                    downloader.data.extend_from_slice(&chunk);
                                    downloader.downloaded_size += chunk.len() as u64;
                                });
                            }
                        }
                    }
                    Ok(None) => {
                        break;
                    },
                    Err(e) => {
                        // 中途断流：最常见的就是 GitHub 直连被掐。
                        // 不要直接把错误抛给用户，先让上层试镜像。
                        bail!("stream from {} ended early: {}", url, e);
                    }
                }
            }
        }
    }

    if let Some(mut f) = dest.take() {
        f.flush().await?;
    }
    if let Some(d) = DOWNLOADERS.lock().unwrap().get_mut(id) {
        // 有些服务器不给 Content-Length，走不到 HEAD 分支；
        // 真下完了就按实际收到的字节数对齐，避免进度条永远差一截。
        if d.total_size.is_none() {
            d.total_size = Some(d.downloaded_size);
        }
    }
    Ok(Some(true))
}

fn finish_download(id: &str, is_all_downloaded: bool, auto_del_dur: Option<Duration>) {
    if let Some(ref mut downloader) = DOWNLOADERS.lock().unwrap().get_mut(id) {
        downloader.finished = true;
    }
    if is_all_downloaded {
        let id_del = id.to_string();
        if let Some(dur) = auto_del_dur {
            tokio::spawn(async move {
                tokio::time::sleep(dur).await;
                DOWNLOADERS.lock().unwrap().remove(&id_del);
            });
        }
    }
}

pub fn get_download_data(id: &str) -> ResultType<DownloadData> {
    let downloaders = DOWNLOADERS.lock().unwrap();
    if let Some(downloader) = downloaders.get(id) {
        let downloaded_size = downloader.downloaded_size;
        let total_size = downloader.total_size.clone();
        let error = downloader.error.clone();
        let data = if total_size.unwrap_or(0) == downloaded_size && downloader.path.is_none() {
            downloader.data.clone()
        } else {
            Vec::new()
        };
        let path = downloader.path.clone();
        let download_data = DownloadData {
            data,
            path,
            total_size,
            downloaded_size,
            error,
        };
        Ok(download_data)
    } else {
        bail!("Downloader not found")
    }
}

pub fn cancel(id: &str) {
    if let Some(downloader) = DOWNLOADERS.lock().unwrap().get(id) {
        // downloader.is_canceled.store(true, Ordering::SeqCst);
        // The receiver may not be able to receive the cancel signal, so we also set the atomic bool to true
        let _ = downloader.tx_cancel.send(());
    }
}

pub fn remove(id: &str) {
    let _ = DOWNLOADERS.lock().unwrap().remove(id);
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 手动验证镜像回退：第一个地址故意用一个必然失败的，
    /// 第二个用真实可用的镜像，确认下载能完整走完、进度能到 100%。
    ///
    /// 默认 ignore，因为要联网。需要时手动跑：
    ///   cargo test --lib downloader --features flutter,hwcodec,vram -- --ignored --nocapture
    #[test]
    #[ignore]
    fn download_falls_back_to_mirror() {
        let file_name = "fulldesk-mirror-test.bin";
        let path = std::env::temp_dir().join(file_name);
        std::fs::remove_file(&path).ok();

        let real = "https://github.com/1474282816/rustdesk_horizon/releases/download/v1.0.3/fulldesk-1.0.3-x86_64.exe";
        // 候选列表不能依赖本机配置（用户可能把 update-source 固定成某个镜像），
        // 所以这里手工构造：第一个必然失败，第二个是真实可用的镜像。
        // 断言的是「第一个失败后还会继续走第二个」，也就是回退逻辑本身。
        let urls = vec![
            "https://definitely-not-exist.invalid/fulldesk.exe".to_string(),
            format!("https://gh-proxy.com/{}", real),
        ];
        println!("candidates: {:?}", urls);

        let id = download_file_with_candidates(urls, Some(path.clone()), None).unwrap();
        // 等下载结束（最多 120 秒）
        let deadline = std::time::Instant::now() + Duration::from_secs(120);
        let mut saw_intermediate_progress = false;
        loop {
            let d = get_download_data(&id).unwrap();
            if let Some(err) = d.error {
                panic!("download failed: {}", err);
            }
            if let Some(total) = d.total_size {
                if total > 0 && d.downloaded_size >= total {
                    println!("downloaded {} bytes", d.downloaded_size);
                    break;
                }
                // 进度条能否动起来全靠这个：中途必须能读到已下载字节数
                if d.downloaded_size > 0 && d.downloaded_size < total {
                    saw_intermediate_progress = true;
                }
            }
            if std::time::Instant::now() > deadline {
                panic!("timeout, downloaded={} total={:?}", d.downloaded_size, d.total_size);
            }
            std::thread::sleep(Duration::from_millis(300));
        }
        assert!(
            saw_intermediate_progress,
            "no intermediate progress observed — the progress bar would stay at 0"
        );
        let size = std::fs::metadata(&path).unwrap().len();
        assert!(size > 10_000_000, "file too small: {}", size);
        std::fs::remove_file(&path).ok();
    }
}
