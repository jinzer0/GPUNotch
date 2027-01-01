<div align="center">
  <a href="https://github.com/jinzer0/GPUNotch/releases/latest">
    <img src="docs/images/app-icon.png" width="112" height="112" alt="GPUNotch app icon">
  </a>
  <h1>GPUNotch</h1>
  <p><strong>English</strong> · <a href="docs/readme/README.ko.md">한국어</a> · <a href="docs/readme/README.ja.md">日本語</a> · <a href="docs/readme/README.zh-Hans.md">简体中文</a> · <a href="docs/readme/README.es.md">Español</a></p>
  <p>Monitor remote NVIDIA GPUs from your Mac’s notch and menu bar.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-black?style=flat&amp;logo=apple" alt="macOS 14+">
    <a href="#build-from-source"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat&amp;logo=swift&amp;logoColor=white" alt="Swift 6"></a>
    <a href="https://github.com/jinzer0/GPUNotch/releases/latest"><img src="https://img.shields.io/github/v/release/jinzer0/GPUNotch?style=flat&amp;label=release&amp;logo=github&amp;color=2e7d32" alt="Latest GitHub release"></a>
    <a href="https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb"><img src="https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&amp;logo=homebrew&amp;logoColor=white" alt="Homebrew Cask"></a>
    <a href="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml"><img src="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml/badge.svg?branch=main" alt="Intel macOS validation"></a>
  </p>
  <p><a href="#installation">Installation</a> · <a href="#features">Features</a> · <a href="#add-a-server">Add a server</a></p>
</div>

<p align="center">
  <img src="docs/images/notch-summary.png" width="156" height="57" alt="Idle GPU summary in the notch">
</p>

<p align="center">
  <img src="docs/images/dashboard.png" width="420" height="549" alt="GPUNotch dashboard with server status and GPU metrics">
</p>

## Installation

### DMG

1. Download `GPUNotch-<version>-macOS-universal.dmg`. [Latest release](https://github.com/jinzer0/GPUNotch/releases/latest)
2. Open the DMG and drag **GPUNotch** onto the **Applications** shortcut.
3. Open GPUNotch from the **Applications** folder, then click the chip icon in the menu bar.

The DMG contains an app notarized by Apple. If you download the Universal ZIP from the same release, unzip it and move `GPUNotch.app` to **Applications**.

### Homebrew

```sh
brew install --cask jinzer0/tap/gpunotch
```

To update, run `brew upgrade --cask jinzer0/tap/gpunotch`.

## Requirements

- **Mac** running macOS 14 Sonoma or later, on Apple Silicon or Intel.
- **Server** running Linux with NVIDIA drivers and `nvidia-smi` installed. A regular user account with SSH access can query GPU status.

## Features

- See connection status and idle GPU counts across multiple SSH servers in one dashboard.
- View utilization, VRAM, temperature, and power draw for each GPU, plus compute process owners, PIDs, and names.
- Get macOS notifications when a GPU becomes idle or a remote GPU process is confirmed to have exited.

In **Automatic** mode, moving the pointer near the notch reveals the idle GPU summary. Hover over the camera cutout to expand the dashboard.

## Add a server

1. In Terminal, run `ssh gpu-lab`, replacing `gpu-lab` with your SSH alias or `user@host`. On the first connection, compare the host key fingerprint with the one provided by your server administrator.
2. Check that you can run `nvidia-smi` remotely without interactive input.

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. In the dashboard, click **Add server**. Fill in **Name**, **SSH host**, and **Refresh interval (seconds)**, then click **Save server**. The refresh interval defaults to 5 seconds and can be set from 2 to 300 seconds.

Configure a username, port, private key, or jump host in `~/.ssh/config` and enter the alias in **SSH host**. GPUNotch uses system OpenSSH, your existing SSH keys and agent, and `known_hosts`. If your key has a passphrase, load it into your SSH agent from Terminal.

## FAQ

### Can I use it on a Mac without a notch?

Click the GPUNotch menu bar icon to open the dashboard. On a Mac with a notch, choose **Preferences → Presentation → Menu Bar** to use the menu bar alone.

### How do I get notified when a GPU is free or my process exits?

Allow macOS notifications under **Preferences → Notifications → Enable notifications**. **GPU becomes idle** alerts you when a GPU enters a state with utilization at or below 5% and no compute processes. **GPU process exits** alerts you when a remote process is confirmed to have exited. Enter the case-sensitive remote username in **Process owner** to receive exit alerts for that user only.

### What happens when a connection drops or process details are missing?

If an SSH connection fails temporarily, the last readings are marked as stale. GPU process owners and exit status are shown when the remote account can verify them with `ps`.

## Build from source

Install Xcode or Command Line Tools with Swift 6 or later, then run these commands from the repository.

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

Run `swift test` to test the app.
