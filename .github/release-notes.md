## Windows x64 安装包

两个包走同一条安装链路：装到 `C:\Program Files\RustDesk`、注册服务、写卸载项、装 IDD 虚拟显示器驱动。

| 文件 | 说明 |
|---|---|
| `fulldesk-*-x86_64.exe` | 自解压安装器，双击后自动解包并调起安装脚本（会弹 UAC） |
| `fulldesk-*-x86_64.msi` | 标准 MSI，适合批量部署 / 域环境 |

随便选一个，装完效果一样。

> 想跑纯便携模式（不装服务、不装驱动、只有基础远程功能）：
> 命令行执行 `fulldesk-*-x86_64.exe --portable`

## 安装前必读

本版本沿用 RustDesk 的应用身份：安装目录 `C:\Program Files\RustDesk`、服务名 `RustDesk`、配置目录 `%APPDATA%\RustDesk`、MSI 的 UpgradeCode 也与官方一致。

**装之前请先卸载官方 RustDesk**，否则会互相顶掉。

## 关于驱动证书

虚拟显示器驱动用的是自签名证书（`CN=RustDesk SuperScreen Test`）。安装过程会把这个证书导入本机「受信任的根证书颁发机构」和「受信任的发布者」，否则 Windows 会拒绝加载驱动。

如果你介意这一点，装完可以手动删掉：

```
certutil -delstore Root "RustDesk SuperScreen Test"
```

但删了之后超级屏就用不了。

## 说明

- 未做代码签名，首次运行 SmartScreen 会提示，点「更多信息 → 仍要运行」
- 控制端无需安装
