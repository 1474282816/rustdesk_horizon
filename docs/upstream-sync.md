# 同步上游 RustDesk

本仓库以 rustdesk 官方仓库为上游。这份文档说明**当前同步状态**、**为什么要同步**、
以及**怎么同步**。

---

## 一、当前状态

| 项 | 值 |
|---|---|
| 上游仓库 | `https://github.com/rustdesk/rustdesk`（remote 名 `upstream`） |
| 当前同步点 | `c8fcee54f` = tag `1.5.5`（2026-12-08） |
| 本仓库 HEAD | `c3a6e8e4a`（`master`） |
| 领先上游 | 23 个提交（本仓库自己的改动） |
| 落后上游 | 39 个提交（1.5.5 之后上游的修复） |

### 血缘是完整的

本仓库**有完整的上游历史**，可以一直追溯到 2020-09-28 的
`35b260e13 Initial commit`。这一点很关键：

```bash
# 1.5.5 是当前 master 的祖先 —— 返回 0 表示是
git merge-base --is-ancestor 1.5.5 master && echo "有上游血缘"

# 三方合并的 base
git merge-base master upstream/master
# → c8fcee54fa301850cbe22190e0c2dc38ba4f67bf (1.5.5)
```

所以同步上游是一次**普通的 `git merge`**，不需要 `--allow-unrelated-histories`，
也不需要 graft / replace 之类的嫁接手段。

> 历史备注：早期从 `Rwanbt/rustdesk_horizon` fork 出来的那份代码（现存档在
> `master-legacy` 分支）只有一个孤立根提交 `4188c9c7b`，确实没有上游血缘。
> 以官方 1.5.5 为底座重建之后（见 `git log --oneline -1 ac6ba832d`），
> 血缘已经接上，`master-legacy` 不再使用。

---

## 二、为什么要同步

官方发版节奏不算慢：**2026 年平均 37 天一个版本**，1.5.x 系列平均 31 天。
而且日常提交很密（每天都有合并），像下面这些直接落在本仓库改过的模块上：

- `libdrmtap 0.6.3 / 0.6.4` —— Linux DRM 采集后端
- `privacy mode 2 display` —— 虚拟显示器 / 隐私屏
- `pipewire portal` 映射修复 —— Wayland 采集
- 剪贴板、滚轮、Caps Lock 等输入修复

长期不同步的代价：

1. 上游的安全修复拿不到
2. 越拖越难合 —— 改动累积后，同一个文件的冲突会互相纠缠
3. 构建链（`build.py`、`flutter-build.yml`、`Cargo.toml`）一旦上游大改，
   本地这套定制化的 CI 会失效

---

## 三、同步时机

**建议跟版本，不要追 master。**

- 上游发新 tag（如 `1.5.6`）之后再同步，改动被打包成一个版本，比追零散提交清晰
- 大约每 3～6 周一次
- 不要在上游 master 频繁变动的窗口期同步（会增加无谓冲突）

查看上游有没有新版本：

```bash
git fetch upstream --tags
git tag --sort=-creatordate --format="%(creatordate:short) %(refname:short)" | head -10
```

---

## 四、同步流程

以下命令都在仓库根目录执行。

### 步骤 1：拉取上游，建同步分支

**不要直接在 master 上 merge。** 用独立分支，出问题可以随时丢弃。

```bash
git fetch upstream --tags
git checkout -b sync/1.5.6 origin/master
```

### 步骤 2：预演冲突

正式合并前先看会撞哪些文件，心里有数：

```bash
base=$(git merge-base HEAD upstream/master)
git merge-tree "$base" HEAD upstream/master | grep -A2 "^changed in both"
```

或者直接看两边的改动清单：

```bash
git diff --name-only "$base" HEAD            # 我们改了什么
git diff --name-only "$base" upstream/master # 上游改了什么
```

两边都出现的文件就是要手工解冲突的。

### 步骤 3：合并

```bash
git merge upstream/master --no-commit --no-ff
```

`--no-commit` 是为了在提交前有时间跑编译和测试。

### 步骤 4：按类型解冲突

冲突分四类，处理方式不同：

#### 4.1 直接取上游（我们没实质改动）

```bash
git checkout --theirs -- <文件>
```

适用于：上游的纯修复文件，我们没有定制。

#### 4.2 直接取我们（上游改的是官方发版流程）

```bash
git checkout --ours -- <文件>
```

典型：`.github/workflows/*.yml` 里跟官方 release 相关的部分、
`README.md`（各写各的）。

> 注意：`flutter-build.yml` 是**混合**的 —— 既有我们的定制（镜像、
> `--no-drm` 之外的参数、IDD 校验），也有上游的 CI 修复。
> 这个文件必须手工逐块看，不能整体 ours 或 theirs。

#### 4.3 重新生成（版本号 / 锁文件）

```bash
git checkout --theirs -- Cargo.lock
git checkout --theirs -- Cargo.toml
# 然后把版本号改回我们的
```

`Cargo.lock` 永远不要手工解冲突 —— 取任意一边再让 cargo 重算：

```bash
cargo check --offline --features flutter
```

#### 4.4 逐块合并（核心业务代码）

这些文件两边都有实质改动，**必须逐块读**：

| 文件 | 我们的改动 | 上游的改动 |
|---|---|---|
| `src/server/connection.rs` | 超级屏（`SUPER_SCREEN_VIRTUAL_DISPLAY_INDEX`、`#vd_res` 解析） | 剪贴板、会话相关修复 |
| `src/server/display_service.rs` | 虚拟显示器、DRM 采集切换 | 隐私屏、显示列表 |
| `src/server/video_service.rs` | `CapturerInfo.is_virtual_display` | 视频管线优化 |
| `src/server/uinput.rs` | 动态键盘布局、XWayland 同步 | uinput 会话回收 |
| `src/server/input_service.rs` | 相对鼠标、输入注入 | 滚轮、输入修复 |
| `src/platform/linux.rs` | 虚拟显示器、Mutter/KScreen | uinput、剪贴板 |
| `src/platform/windows.rs` | IDD 驱动、隐私屏 | portable service、ACL |
| `src/privacy_mode/win_virtual_display.rs` | 虚拟屏 | 隐私屏修复 |
| `libs/scrap/src/wayland/pipewire.rs` | Mutter RecordMonitor | portal 映射修复 |
| `flutter/lib/common.dart` | UU 主题 | 通用 UI |
| `flutter/lib/models/input_model.dart` | 相对鼠标 | 输入修复 |

原则：**上游的修复保留，我们的功能保留**。两边改的是不同函数时，通常两个都留；
改的是同一个函数时，看语义，别机械二选一。

### 步骤 5：本地验证

这是硬性要求，不能跳。

```powershell
# Rust 侧（Windows 上能查跨平台代码的语法，但查不了 Linux 专属模块）
$env:LIBCLANG_PATH='E:\llvm\bin'
$env:VCPKG_ROOT='E:\vcpkg'
$env:CARGO_TARGET_DIR='E:\rustdesk_rebuild\target'
cargo check --offline --features flutter

# 一定要带上 drm,drm-wake —— Linux 专属代码只有开这个 feature 才会编译，
# 上一轮就是漏了这一步，导致 drm_capturer.rs 缺字段的错误一直拖到 CI 才暴露
cargo check --offline --features flutter,drm,drm-wake

# Flutter 侧
cd flutter
fvm flutter analyze --no-pub     # 要求 0 error 0 warning
fvm flutter test --no-pub        # 202 个测试应全过
```

补充检查：

```powershell
# 两个自写的脚本测试（不走 flutter_test，要用 dart 直接跑）
dart test\premium_features_test.dart   # 151 passed
dart test\toolbar_cursor_test.dart     # 16 passed

# 构建脚本语法
python -c "import py_compile; py_compile.compile('build.py', doraise=True)"
```

### 步骤 6：CI 预演（只出包，不发布）

推到远端分支，用 `workflow_dispatch` 跑一次，确认全平台能出包：

```bash
git add -A
git commit -m "merge: 同步上游 1.5.6"
git push origin sync/1.5.6
```

然后触发 `Fulldesk Flutter CI`（这个 workflow 是 `upload-artifact: false`，
只构建不发布）：

```bash
gh workflow run flutter-ci.yml --repo 1474282816/rustdesk_horizon --ref sync/1.5.6
```

等全部 job 绿了再进下一步。

### 步骤 7：合并回 master 并发版

```bash
git checkout master
git merge sync/1.5.6
```

**版本号规则**：底座升级跳次版本号（`1.0.x` → `1.1.0`），纯修复跳修订号。

版本号有**三处**必须同步，漏一处 CI 会挂：

```toml
# 1. Cargo.toml:3
version = "1.1.0"
```

```yaml
# 2. flutter/pubspec.yaml:19（+ 后面是 build number，每次发版递增）
version: 1.1.0+2100
```

```toml
# 3. Cargo.lock —— 不要手改，跑一次 cargo 让它自己更新
#    找到 [[package]] name = "rustdesk" 那一段的 version
#    （当前在 Cargo.lock:7065）
```

更新 `Cargo.lock`：

```powershell
cargo check --offline --features flutter
git diff Cargo.lock    # 确认只有 rustdesk 那一段的 version 变了
```

然后提交、打 tag、推送（**推送 tag 会触发发版，务必确认**）：

```bash
git add Cargo.toml Cargo.lock flutter/pubspec.yaml
git commit -m "chore: 版本号 1.1.0"
git push origin master

git tag -a v1.1.0 -m "Fulldesk 1.1.0 · 同步上游 1.5.6"
git push origin refs/tags/v1.1.0
```

推送 tag 会触发 `Fulldesk Tag Build`（`.github/workflows/flutter-tag.yml`），
它会调 `flutter-build.yml` 构建全部平台并创建 Release。CI 里有一道硬校验：

```
Verify version matches tag
  Cargo.toml version == $VERSION（tag 去掉 v 前缀）
```

不一致会直接 `exit 1`，所以上面三处版本号必须都对上。

---

## 五、踩过的坑

这些是实际踩过的，写下来避免重复：

### 5.1 `cargo check` 不带 `drm` feature 会漏掉 Linux 专属代码

`src/server/drm_capturer.rs`、`libs/scrap/src/common/drmtap_dl.rs` 这些文件
被 `#[cfg(all(target_os = "linux", feature = "drm"))]` 包着，Windows 上
默认的 `cargo check --features flutter` **根本不会编译它们**。

必须额外跑一次：

```bash
cargo check --offline --features flutter,drm,drm-wake
```

### 5.2 `build.py` 的 deb 暂存目录是绝对路径

`build_flutter_deb` 里 `tmpdeb = '/tmp/tmpdeb-rustdesk'`（绝对路径，为绕开
NTFS 权限问题），但函数已经 `chdir('flutter')`。所有引用暂存目录的地方
都必须用 `DEB_STAGE_DIR` 常量，不能用相对路径 `tmpdeb/`，否则会找不到文件。

### 5.3 `main_check_update_manual` 的 FFI 符号必须两端都在

frb 生成的 `src/bridge_generated.rs` 无条件引用这个函数，所以它不能整体加
`#[cfg(not(android/ios))]`，只能函数内部按平台分支。

### 5.4 macOS 和 iOS 抢同一个 runner

两个 job 都要 `macos-latest`，同时排队时 GitHub 只给一个，另一个等满
15 分钟被自动取消。已经改成 iOS 的 `needs` 串在 macOS 之后。

### 5.5 Maven Central 在 CI 上持续 429

Gradle 的 `init.d/mirrors.gradle` 用 `beforeSettings` 钩子把所有 settings
（含 Flutter SDK 自带的 included build）的仓库换成阿里云镜像。改这块时注意
`beforeSettings` 而不是 `settingsEvaluated` —— 后者覆盖不到 included build。

### 5.6 不要用 `git fetch --depth=N`

会把仓库变成 shallow，**截断历史**，导致 `merge-base` 算出错误结果。
如果已经踩了：

```bash
git fetch --unshallow
```

### 5.7 版本号三处不同步，`--locked` 构建直接失败

`Cargo.toml` 改了但 `Cargo.lock` 里 `[[package]] name = "rustdesk"` 那段
还是旧版本号，CI 的 `cargo build --locked` 会报：

```
the lock file Cargo.lock needs to be updated but --locked was passed
```

---

## 六、本仓库的定制点（合并时注意保护）

同步上游时，下面这些是本仓库独有、**不能被上游覆盖**的：

### Rust 侧

| 路径 | 作用 |
|---|---|
| `src/virtual_display_manager.rs` | 虚拟显示器管理（IDD / EVDI / CGVirtualDisplay） |
| `src/server/drm_capturer.rs` | Linux DRM 采集消费者 |
| `src/update_hash.rs` | 更新包 sha256 校验 |
| `src/server/connection.rs` | 超级屏（`SUPER_SCREEN_VIRTUAL_DISPLAY_INDEX`、`#vd_res`） |
| `src/common.rs` | 更新源（`UPDATE_REPO` / `UPDATE_MIRRORS` / `OPTION_UPDATE_SOURCE`） |
| `src/updater.rs` | `fulldesk-*` 资产命名、镜像下载候选 |

### Flutter 侧

| 路径 | 作用 |
|---|---|
| `flutter/lib/common/uu_theme.dart` | UU 主题色板 |
| `flutter/lib/desktop/widgets/uu/` | UU 风格桌面外壳（侧栏、连接卡片、设备墙） |
| `flutter/lib/mobile/widgets/uu_mobile.dart` | UU 风格移动端 |
| `flutter/lib/desktop/widgets/remote_toolbar.dart` | 悬浮球工具栏 + 超级屏菜单 |
| `flutter/lib/desktop/widgets/update_progress.dart` | 侧栏下载进度 |

### 构建 / CI

| 路径 | 作用 |
|---|---|
| `build.py` | deb 打包、libdrmtap 集成、`DEB_STAGE_DIR` |
| `.github/workflows/flutter-build.yml` | 镜像、vcpkg/NDK 版本、IDD 校验、版本校验 |
| `.github/patches/` | Flutter 源码补丁（下拉菜单过滤） |
| `res/windows/` | IDD 驱动可信源 |

---

## 七、检查清单

同步完成后，逐项打勾：

- [ ] `git merge-base --is-ancestor <新上游 tag> HEAD` 返回 0
- [ ] `cargo check --offline --features flutter` 通过
- [ ] `cargo check --offline --features flutter,drm,drm-wake` 通过
- [ ] `fvm flutter analyze --no-pub` 0 error 0 warning
- [ ] `fvm flutter test --no-pub` 全过
- [ ] `dart test\premium_features_test.dart` 151 passed
- [ ] `dart test\toolbar_cursor_test.dart` 16 passed
- [ ] `python -c "import py_compile; py_compile.compile('build.py', doraise=True)"` 通过
- [ ] 超级屏菜单还在（`flutter/lib/desktop/widgets/remote_toolbar.dart` 里搜 `showSuperScreenMenu`）
- [ ] 更新源下拉框还在（`kOptionUpdateSource`）
- [ ] CI 预演全绿（`gh workflow run flutter-ci.yml`）
- [ ] 版本号三处一致（`Cargo.toml` / `flutter/pubspec.yaml` / `Cargo.lock`）
- [ ] tag 推送前已确认发版意图

---

## 八、回滚

同步分支出问题时：

```bash
# 丢弃同步分支
git checkout master
git branch -D sync/1.5.6
git push origin --delete sync/1.5.6
```

如果已经合并进 master 但还没发版：

```bash
git reset --hard <合并前的 master SHA>
git push --force-with-lease origin master
```

如果已经发版：不要 force push，用 `git revert -m 1 <merge SHA>` 生成回滚提交，
再发一个修订版本。

---

## 九、附：常用命令速查

```bash
# 看上游新版本
git fetch upstream --tags
git tag --sort=-creatordate --format="%(creatordate:short) %(refname:short)" | head -10

# 看落后多少
git rev-list --count HEAD..upstream/master

# 看会冲突哪些文件
base=$(git merge-base HEAD upstream/master)
git merge-tree "$base" HEAD upstream/master | grep -A2 "^changed in both"

# 看某个文件两边各改了什么
git diff "$base" HEAD -- <文件>
git diff "$base" upstream/master -- <文件>

# 取上游/自己的版本
git checkout --theirs -- <文件>
git checkout --ours -- <文件>

# 解完冲突后确认没有遗留标记
grep -rn "^<<<<<<<\|^>>>>>>>" --include="*.rs" --include="*.dart" --include="*.yml" src libs flutter .github
```
