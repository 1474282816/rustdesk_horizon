<div align="center">

<img src="res/Banner_RustDesk_horizon.png" alt="RustDesk Horizon" >

# RustDesk Horizon <img src="res/logo.svg" alt="RustDesk Horizon" >

**Self-hosted remote desktop — with Virtual Display support**

A fork of [RustDesk](https://github.com/rustdesk/rustdesk) focused on one core addition: using a smartphone or tablet as a secondary monitor over the network, without any cloud dependency.

[![Fork](https://img.shields.io/badge/fork-rustdesk%2Frustdesk-blue?style=flat-square)](https://github.com/rustdesk/rustdesk)
[![Commits ahead](https://img.shields.io/badge/commits%20ahead-46-green?style=flat-square)](https://github.com/Rwanbt/rustdesk_horizon/commits/Dev)
[![Branch](https://img.shields.io/badge/branch-Dev-orange?style=flat-square)](https://github.com/Rwanbt/rustdesk_horizon/tree/Dev)
[![License](https://img.shields.io/badge/license-AGPL--3.0-red?style=flat-square)](LICENSE)
[![Rust](https://img.shields.io/badge/Rust-1.75+-000000?style=flat-square&logo=rust)](https://www.rust-lang.org/)
[![Flutter](https://img.shields.io/badge/Flutter-Dart-02569B?style=flat-square&logo=flutter)](https://flutter.dev/)

</div>

---

## What this fork adds

RustDesk is a solid self-hosted remote desktop solution. This fork extends it with **Virtual Display** — the ability to create a secondary monitor on the host machine, streamed live to a phone or tablet acting as a real second screen.

Everything else from RustDesk (relay server, P2P, E2E encryption, file transfer) remains unchanged.

---

## Platform support

| Platform | Driver | Status |
|---|---|---|
| **Windows** | IDD — Indirect Display Driver (`libs/virtual_display/`) | ✅ Stable |
| **Linux** | EVDI — kernel module + libevdi.so | 🧪 Experimental |
| **macOS** | CGVirtualDisplay API (14.6+) | ⚠️ Not yet tested |
Desktop versions use Flutter or Sciter (deprecated) for GUI. This tutorial is for Sciter only, since it is easier and more friendly to start. Check out our [CI](https://github.com/rustdesk/rustdesk/blob/master/.github/workflows/flutter-build.yml) for building the Flutter version.

> Linux support is functional on X11 but unstable on Wayland/GNOME. macOS builds compile but have not been validated on hardware. Contributions welcome.

---

## Added features (vs upstream)

### Virtual Display
- Cross-platform display driver abstraction (Windows IDD, Linux EVDI, macOS CGVirtualDisplay)
- Resolution picker UI directly in the Flutter toolbar
- Custom resolution support via `CUSTOM_VD_RESOLUTION`
- EDID generation (sRGB standard) for proper monitor detection
- `VdController` state machine managing display lifecycle (`Create / Deferred / Skipped`)

### UX & Mobile
- Auto-hiding toolbar on mobile — more usable screen real estate during sessions
- Low-latency defaults enabled out of the box: H264 codec, adaptive FPS, automatic resolution

### Infrastructure
- `hbb_common` forked as [`Rwanbt/hbb_common`](https://github.com/Rwanbt/hbb_common) and integrated as a submodule
- PowerShell build & Windows service install scripts (`build_and_install.ps1`)
- App identity fully renamed (Cargo.toml, EN/FR UI strings, service names)

---

## Tech stack

| Layer | Technology |
|---|---|
| Backend | Rust 1.75+ (Edition 2021) |
| UI | Flutter / Dart |
| FFI | flutter_rust_bridge |
| Video codecs | VP8/VP9 · H264 · H265 · hwcodec |
| Transport | WebRTC · TCP/UDP hole punching |
| Build | Docker · Cargo · PowerShell (Windows) |

---

## Getting started

This fork shares the same build process as upstream RustDesk. Follow the [official build guide](https://rustdesk.com/docs/en/dev/build/) for your platform, then clone this repo instead:

```sh
git clone --recurse-submodules https://github.com/Rwanbt/rustdesk_horizon
cd rustdesk_horizon
git checkout Dev
```

> `--recurse-submodules` is required — `hbb_common` is a forked submodule at `Rwanbt/hbb_common`.

### Windows (recommended — Virtual Display fully supported)

```sh
# After setting up Rust + vcpkg per the upstream guide:
.\build_and_install.ps1
sudo zypper install gcc-c++ git curl wget nasm yasm gcc gtk3-devel clang libxcb-devel libXfixes-devel cmake alsa-lib-devel gstreamer-devel gstreamer-plugins-base-devel xdotool-devel
```

### Linux

```sh
# Standard Rust + Flutter build (see upstream guide for distro-specific deps)
cargo run
sudo yum -y install gcc-c++ git curl wget nasm yasm gcc gtk3-devel clang libxcb-devel libxdo-devel libXfixes-devel pulseaudio-libs-devel cmake alsa-lib-devel gstreamer1-devel gstreamer1-plugins-base-devel
```

---

## Repository structure (additions)

```
libs/
  virtual_display/            # IDD Windows driver
src/
  virtual_display_manager.rs  # Cross-platform VD orchestration
  platform/
    windows.rs                # IDD integration
    linux.rs                  # EVDI integration
    macos.rs                  # CGVirtualDisplay integration
build_and_install.ps1         # Windows build + service install script
```

---

## Roadmap

- [ ] EVDI stabilization on Linux Wayland / GNOME
- [ ] macOS hardware validation (CGVirtualDisplay)
- [ ] GPU cursor rendering fix (virtual display sessions)
- [ ] iOS client via SideStore (IPA sideloading)
- [ ] Video pipeline optimization for virtual display streams
- [ ] Sync with upstream RustDesk (182 commits behind master)

---

## Related

- [RustDesk](https://github.com/rustdesk/rustdesk) — upstream project
- [Rwanbt/hbb_common](https://github.com/Rwanbt/hbb_common) — forked common library used as submodule
- [rustdesk/rustdesk-server](https://github.com/rustdesk/rustdesk-server) — self-hosted relay/rendezvous server (unchanged, use upstream)

---

## Contributing

Issues and PRs welcome, especially for Linux Wayland and macOS validation.
For anything related to the base RustDesk functionality, please contribute upstream first.

---

<div align="center">

Forked from [rustdesk/rustdesk](https://github.com/rustdesk/rustdesk) · AGPL-3.0 License
Note that the first build may take longer before dependencies are cached, subsequent builds will be faster. Additionally, if you need to specify different arguments to the build command, you may do so at the end of the command in the `<OPTIONAL-ARGS>` position. For instance, if you wanted to build an optimized release version, you would run the command above followed by `--release`. The resulting executable will be available in the target folder on your system, and can be run with:

```sh
target/debug/rustdesk
```

Or, if you're running a release executable:

```sh
target/release/rustdesk
```

Please ensure that you run these commands from the root of the RustDesk repository, or the application may not find the required resources. Also note that other cargo subcommands such as `install` or `run` are not currently supported via this method as they would install or run the program inside the container instead of the host.

## File Structure

- **[libs/hbb_common](https://github.com/rustdesk/hbb_common)**: config, tcp/udp wrapper, and some other utility functions shared with the server
- **[libs/base](https://github.com/rustdesk/rustdesk/tree/master/libs/base)**: protobuf, fs functions for file transfer, keyboard and platform code used only by this app
- **[libs/scrap](https://github.com/rustdesk/rustdesk/tree/master/libs/scrap)**: screen capture and video codecs
- **[libs/enigo](https://github.com/rustdesk/rustdesk/tree/master/libs/enigo)**: platform specific keyboard/mouse control
- **[libs/clipboard](https://github.com/rustdesk/rustdesk/tree/master/libs/clipboard)**: file copy and paste implementation for Windows, Linux, macOS.
- **[src/ui](https://github.com/rustdesk/rustdesk/tree/master/src/ui)**: obsolete Sciter UI (deprecated)
- **[src/server](https://github.com/rustdesk/rustdesk/tree/master/src/server)**: audio/clipboard/input/video services, and network connections
- **[src/client.rs](https://github.com/rustdesk/rustdesk/tree/master/src/client.rs)**: start a peer connection
- **[src/rendezvous_mediator.rs](https://github.com/rustdesk/rustdesk/tree/master/src/rendezvous_mediator.rs)**: Communicate with [rustdesk-server](https://github.com/rustdesk/rustdesk-server), wait for remote direct (TCP hole punching) or relayed connection
- **[src/platform](https://github.com/rustdesk/rustdesk/tree/master/src/platform)**: platform specific code
- **[flutter](https://github.com/rustdesk/rustdesk/tree/master/flutter)**: Flutter code for desktop and mobile

## Screenshots

![Connection Manager](https://github.com/rustdesk/rustdesk/assets/28412477/db82d4e7-c4bc-4823-8e6f-6af7eadf7651)

![Connected to a Windows PC](https://github.com/rustdesk/rustdesk/assets/28412477/9baa91e9-3362-4d06-aa1a-7518edcbd7ea)

![File Transfer](https://github.com/rustdesk/rustdesk/assets/28412477/39511ad3-aa9a-4f8c-8947-1cce286a46ad)

![TCP Tunneling](https://github.com/rustdesk/rustdesk/assets/28412477/78e8708f-e87e-4570-8373-1360033ea6c5)

</div>
