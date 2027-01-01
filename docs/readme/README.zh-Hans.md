<div align="center">
  <a href="https://github.com/jinzer0/GPUNotch/releases/latest">
    <img src="../images/app-icon.png" width="112" height="112" alt="GPUNotch 应用图标">
  </a>
  <h1>GPUNotch</h1>
  <p><a href="../../README.md">English</a> · <a href="README.ko.md">한국어</a> · <a href="README.ja.md">日本語</a> · <strong>简体中文</strong> · <a href="README.es.md">Español</a></p>
  <p>在 Mac 的刘海和菜单栏中监控远程 NVIDIA GPU。</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-black?style=flat&amp;logo=apple" alt="macOS 14+">
    <a href="#从源码构建"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat&amp;logo=swift&amp;logoColor=white" alt="Swift 6"></a>
    <a href="https://github.com/jinzer0/GPUNotch/releases/latest"><img src="https://img.shields.io/github/v/release/jinzer0/GPUNotch?style=flat&amp;label=release&amp;logo=github&amp;color=2e7d32" alt="Latest GitHub release"></a>
    <a href="https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb"><img src="https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&amp;logo=homebrew&amp;logoColor=white" alt="Homebrew Cask"></a>
    <a href="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml"><img src="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml/badge.svg?branch=main" alt="Intel macOS validation"></a>
  </p>
  <p><a href="#安装">安装</a> · <a href="#功能">功能</a> · <a href="#添加服务器">添加服务器</a></p>
</div>

<p align="center">
  <img src="../images/notch-summary.png" width="156" height="57" alt="刘海中的空闲 GPU 摘要">
</p>

<p align="center">
  <img src="../images/dashboard.png" width="420" height="549" alt="显示服务器状态和 GPU 指标的 GPUNotch 面板">
</p>

## 安装

### DMG

1. 从最新发布中下载 `GPUNotch-<版本>-macOS-universal.dmg`。[最新发布](https://github.com/jinzer0/GPUNotch/releases/latest)
2. 打开 DMG，将 **GPUNotch** 拖到 **Applications** 快捷方式上。
3. 在**应用程序**文件夹中启动 GPUNotch，然后点击菜单栏中的芯片图标。

DMG 中的应用已通过 Apple 公证。也可以下载同一版本的 Universal ZIP，解压后将 `GPUNotch.app` 移到**应用程序**文件夹。

### Homebrew

```sh
brew install --cask jinzer0/tap/gpunotch
```

运行 `brew upgrade --cask jinzer0/tap/gpunotch` 更新。

## 系统要求

- **Mac** 需要 macOS 14 Sonoma 或更高版本，支持 Apple Silicon 和 Intel。
- **服务器**需要运行 Linux，安装 NVIDIA 驱动程序和 `nvidia-smi`。能通过 SSH 登录的普通用户账户即可查询 GPU 状态。

## 功能

- 在同一个面板中查看多台 SSH 服务器的连接状态和空闲 GPU 数量。
- 查看每块 GPU 的利用率、显存、温度、功耗，以及计算进程的所有者、PID 和名称。
- 当 GPU 进入空闲状态或确认远程 GPU 进程已退出时，接收 macOS 通知。

在 **Automatic** 模式下，指针靠近刘海时会显示空闲 GPU 摘要。将指针移到摄像头区域，面板便会展开。

## 添加服务器

1. 在终端中运行 `ssh gpu-lab`，将 `gpu-lab` 替换为实际的 SSH 别名或 `user@host`。首次连接时，请核对服务器管理员提供的主机密钥指纹。
2. 确认无需交互输入即可在远程执行 `nvidia-smi`。

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. 在面板中点击 **Add server**，填写 **Name**、**SSH host** 和 **Refresh interval (seconds)**，然后点击 **Save server**。默认刷新间隔为 5 秒，可以设置为 2 至 300 秒。

在 `~/.ssh/config` 中配置用户名、端口、私钥或跳板机，并在 **SSH host** 中填写对应的别名。GPUNotch 使用系统 OpenSSH、现有 SSH 密钥与代理，以及 `known_hosts`。如果密钥有口令，请先在终端中将密钥添加到 SSH 代理。

## 常见问题

### 没有刘海的 Mac 可以使用吗？

点击菜单栏中的 GPUNotch 图标即可打开面板。在有刘海的 Mac 上，也可以通过 **Preferences → Presentation → Menu Bar** 选择菜单栏模式。

### 如何接收 GPU 空闲或进程退出的通知？

在 **Preferences → Notifications → Enable notifications** 中允许 macOS 通知。当 GPU 进入利用率不超过 5% 且无计算进程的状态时，**GPU becomes idle** 会发送通知。**GPU process exits** 会在确认远程进程已退出后通知你。若只想接收指定用户的进程退出通知，请在 **Process owner** 中填写区分大小写的远程用户名。

### 连接断开或无法获取进程信息时会怎样？

SSH 暂时连接失败时，面板会保留上次读取的值，并将其标为旧数据。GPU 进程的所有者和退出状态以远程账户通过 `ps` 可确认的信息为准。

## 从源码构建

安装支持 Swift 6 或更高版本的 Xcode 或 Command Line Tools，然后在仓库目录中运行以下命令。

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

使用 `swift test` 运行测试。
