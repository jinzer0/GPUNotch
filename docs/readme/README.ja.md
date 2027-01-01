<div align="center">
  <a href="https://github.com/jinzer0/GPUNotch/releases/latest">
    <img src="../images/app-icon.png" width="112" height="112" alt="GPUNotch のアイコン">
  </a>
  <h1>GPUNotch</h1>
  <p><a href="../../README.md">English</a> · <a href="README.ko.md">한국어</a> · <strong>日本語</strong> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.es.md">Español</a></p>
  <p>Mac のノッチとメニューバーからリモートの NVIDIA GPU を監視します。</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-black?style=flat&amp;logo=apple" alt="macOS 14+">
    <a href="#ソースからビルド"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat&amp;logo=swift&amp;logoColor=white" alt="Swift 6"></a>
    <a href="https://github.com/jinzer0/GPUNotch/releases/latest"><img src="https://img.shields.io/github/v/release/jinzer0/GPUNotch?style=flat&amp;label=release&amp;logo=github&amp;color=2e7d32" alt="Latest GitHub release"></a>
    <a href="https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb"><img src="https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&amp;logo=homebrew&amp;logoColor=white" alt="Homebrew Cask"></a>
    <a href="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml"><img src="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml/badge.svg?branch=main" alt="Intel macOS validation"></a>
  </p>
  <p><a href="#インストール">インストール</a> · <a href="#主な機能">主な機能</a> · <a href="#サーバーの追加">サーバーの追加</a></p>
</div>

<p align="center">
  <img src="../images/notch-summary.png" width="156" height="57" alt="ノッチに表示されるアイドル GPU の概要">
</p>

<p align="center">
  <img src="../images/dashboard.png" width="420" height="549" alt="サーバーの状態と GPU の測定値を表示するダッシュボード">
</p>

## インストール

### DMG

1. 最新リリースから `GPUNotch-<バージョン>-macOS-universal.dmg` をダウンロードします。[最新リリース](https://github.com/jinzer0/GPUNotch/releases/latest)
2. DMG を開き、**GPUNotch** を **Applications** のショートカットへドラッグします。
3. **アプリケーション**フォルダから GPUNotch を起動し、メニューバーのチップアイコンをクリックします。

DMG には Apple の公証を受けたアプリが含まれています。同じリリースの Universal ZIP を使う場合は、展開した `GPUNotch.app` を**アプリケーション**フォルダに移動してください。

### Homebrew

```sh
brew install --cask jinzer0/tap/gpunotch
```

更新するには `brew upgrade --cask jinzer0/tap/gpunotch` を実行します。

## 動作要件

- **Mac**は macOS 14 Sonoma 以降が必要です。Apple Silicon と Intel に対応しています。
- **サーバー**は NVIDIA ドライバーと `nvidia-smi` が入った Linux が必要です。SSH 接続できる一般ユーザーアカウントで状態を取得できます。

## 主な機能

- 複数の SSH サーバーの接続状態と、アイドル状態の GPU 数をまとめて確認できます。
- GPU ごとの使用率、VRAM、温度、消費電力に加え、計算プロセスの所有者、PID、名前を表示します。
- GPU がアイドル状態になったときや、リモートで GPU プロセスの終了を確認したときに macOS の通知を送ります。

**Automatic** モードでは、ポインタをノッチに近づけるとアイドル GPU の概要が表示されます。カメラの切り欠きにポインタを合わせるとダッシュボードが開きます。

## サーバーの追加

1. ターミナルで `ssh gpu-lab` を実行します。`gpu-lab` は実際の SSH エイリアスまたは `user@host` に置き換えてください。初回接続時は、サーバー管理者に確認したホスト鍵の指紋と照合します。
2. 対話入力なしでリモートの `nvidia-smi` が実行できることを確認します。

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. ダッシュボードで **Add server** をクリックし、**Name**、**SSH host**、**Refresh interval (seconds)** を入力して **Save server** をクリックします。更新間隔の初期値は 5 秒で、2〜300 秒の範囲で設定できます。

ユーザー名、ポート、秘密鍵、踏み台ホストは `~/.ssh/config` で設定し、そのエイリアスを **SSH host** に入力します。GPUNotch はシステムの OpenSSH、既存の SSH 鍵とエージェント、`known_hosts` を使用します。鍵にパスフレーズが設定されている場合は、ターミナルから SSH エージェントに読み込ませてください。

## よくある質問

### ノッチがない Mac でも使えますか？

メニューバーの GPUNotch アイコンをクリックするとダッシュボードが開きます。ノッチのある Mac でも、**Preferences → Presentation → Menu Bar** を選ぶとメニューバーから利用できます。

### GPU が空いたときや自分のプロセスが終了したときに通知を受け取れますか？

**Preferences → Notifications → Enable notifications** で macOS の通知を許可します。**GPU becomes idle** は、GPU 使用率が 5% 以下で計算プロセスがない状態に切り替わったときに通知します。**GPU process exits** はリモートで終了が確認されたプロセスについて通知します。**Process owner** に大文字と小文字を区別してリモートのユーザー名を入力すると、そのユーザーの終了通知に絞れます。

### 接続が切れたり、プロセス情報を取得できなかったりするとどうなりますか？

SSH 接続に一時的に失敗した場合は、最後に取得した値が古いデータとして表示されます。GPU プロセスの所有者と終了情報は、リモートアカウントが `ps` で確認できる範囲で表示されます。

## ソースからビルド

Swift 6 以降に対応した Xcode または Command Line Tools をインストールし、リポジトリで次のコマンドを実行します。

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

`swift test` でテストを実行できます。
