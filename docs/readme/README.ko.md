<div align="center">
  <a href="https://github.com/jinzer0/GPUNotch/releases/latest">
    <img src="../images/app-icon.png" width="112" height="112" alt="GPUNotch 앱 아이콘">
  </a>
  <h1>GPUNotch</h1>
  <p><a href="../../README.md">English</a> · <strong>한국어</strong> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.es.md">Español</a></p>
  <p>Mac의 노치와 메뉴 막대에서 원격 NVIDIA GPU 서버를 모니터링합니다.</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B-black?style=flat&amp;logo=apple" alt="macOS 14+">
    <a href="#소스에서-빌드"><img src="https://img.shields.io/badge/Swift-6-F05138?style=flat&amp;logo=swift&amp;logoColor=white" alt="Swift 6"></a>
    <a href="https://github.com/jinzer0/GPUNotch/releases/latest"><img src="https://img.shields.io/github/v/release/jinzer0/GPUNotch?style=flat&amp;label=release&amp;logo=github&amp;color=2e7d32" alt="Latest GitHub release"></a>
    <a href="https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb"><img src="https://img.shields.io/badge/Homebrew-Cask-FBB040?style=flat&amp;logo=homebrew&amp;logoColor=white" alt="Homebrew Cask"></a>
    <a href="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml"><img src="https://github.com/jinzer0/GPUNotch/actions/workflows/macos-validation.yml/badge.svg?branch=main" alt="Intel macOS validation"></a>
  </p>
  <p><a href="#설치">설치</a> · <a href="#주요-기능">주요 기능</a> · <a href="#서버-추가">서버 추가</a></p>
</div>

<p align="center">
  <img src="../images/notch-summary.png" width="156" height="57" alt="노치에 표시된 유휴 GPU 요약">
</p>

<p align="center">
  <img src="../images/dashboard.png" width="420" height="549" alt="서버 상태와 GPU 사용률, VRAM, 온도, 전력을 보여주는 GPUNotch 대시보드">
</p>

## 설치

### DMG

1. 최신 릴리스에서 `GPUNotch-<버전>-macOS-universal.dmg`를 내려받으세요. [최신 릴리스](https://github.com/jinzer0/GPUNotch/releases/latest)
2. DMG를 열고 **GPUNotch**를 **Applications** 바로가기로 드래그하세요.
3. **응용 프로그램** 폴더에서 GPUNotch를 실행한 뒤 메뉴 막대의 칩 아이콘을 누르세요.

DMG에는 Apple 공증을 받은 앱이 들어 있습니다. 같은 릴리스에서 Universal ZIP을 받았다면 압축을 풀고 `GPUNotch.app`을 **응용 프로그램** 폴더로 옮기세요.

### Homebrew

```sh
brew install --cask jinzer0/tap/gpunotch
```

업데이트하려면 `brew upgrade --cask jinzer0/tap/gpunotch`를 실행하세요.

## 요구 사항

- **Mac**은 macOS 14 Sonoma 이상이 필요합니다. Apple Silicon과 Intel을 지원합니다.
- **서버**는 NVIDIA 드라이버와 `nvidia-smi`가 설치된 Linux가 필요합니다. SSH로 접속할 수 있는 일반 사용자 계정으로 조회할 수 있습니다.

## 주요 기능

- 여러 SSH 서버의 연결 상태와 유휴 GPU 수를 한 화면에서 확인합니다.
- GPU별 사용률, VRAM, 온도, 전력 소비량과 연산 프로세스의 소유자, PID, 이름을 표시합니다.
- GPU가 유휴 상태로 전환되거나 원격에서 GPU 프로세스 종료가 확인되면 macOS 알림을 보냅니다.

자동 모드에서는 노치에 커서를 가까이 가져가면 유휴 GPU 요약이 나타납니다. 커서를 카메라 컷아웃에 올리면 대시보드가 펼쳐집니다.

## 서버 추가

1. 터미널에서 `ssh gpu-lab`로 서버에 접속하세요. `gpu-lab`은 실제 SSH 별칭이나 `user@host`로 바꾸세요. 처음 접속할 때는 서버 관리자에게 확인한 호스트 키 지문과 비교하세요.
2. 대화형 입력 없이 원격 `nvidia-smi`를 실행할 수 있는지 확인하세요.

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. 대시보드에서 **Add server**를 누르고 **Name**, **SSH host**, **Refresh interval (seconds)**를 입력한 뒤 **Save server**를 누르세요. 새로고침은 기본 5초이며 2~300초 사이로 설정할 수 있습니다.

사용자, 포트, 개인 키, 점프 호스트는 `~/.ssh/config`에 설정하고 해당 별칭을 **SSH host**에 입력하세요. GPUNotch는 시스템 OpenSSH, 기존 SSH 키와 에이전트, `known_hosts`를 사용합니다. 키에 암호문이 있다면 터미널에서 SSH 에이전트에 로드하세요.

## 자주 묻는 질문

### 노치가 없는 Mac에서도 사용할 수 있나요?

메뉴 막대의 GPUNotch 아이콘을 누르면 대시보드가 열립니다. 노치가 있는 Mac에서도 **Preferences → Presentation → Menu Bar**를 선택하면 메뉴 막대만 사용할 수 있습니다.

### GPU가 비거나 내 프로세스가 끝나면 어떻게 알림을 받나요?

**Preferences → Notifications → Enable notifications**에서 macOS 알림을 허용하세요. **GPU becomes idle**은 GPU 사용률이 5% 이하이고 연산 프로세스가 없는 상태로 바뀔 때 알립니다. **GPU process exits**는 원격에서 종료가 확인된 프로세스를 알립니다. **Process owner**에 원격 사용자 이름을 대소문자까지 정확하게 입력하면 해당 사용자의 프로세스 종료만 알립니다.

### 연결이 끊기거나 프로세스 정보가 비어 있으면 어떻게 표시되나요?

일시적으로 SSH 연결에 실패하면 마지막 조회 값을 이전 데이터로 표시합니다. GPU 프로세스의 소유자와 종료 여부는 원격 계정이 `ps`로 확인할 수 있는 범위에서 표시합니다.

## 소스에서 빌드

Swift 6 이상을 지원하는 Xcode 또는 Command Line Tools를 설치한 뒤 저장소에서 다음 명령을 실행하세요.

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

테스트는 `swift test`로 실행합니다.
