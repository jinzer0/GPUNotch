# GPUNotch

macOS 노치 또는 메뉴바에서 원격 NVIDIA GPU 서버의 상태를 확인합니다. 여러 서버의 GPU 사용률, VRAM, 온도, 전력 소비량과 GPU 연산 프로세스의 소유자, PID, 프로세스 이름을 볼 수 있습니다. GPU가 유휴 상태로 전환되거나 프로세스가 종료되면 macOS 알림을 받을 수 있습니다.

## 설치

macOS 14 Sonoma 이상이 필요합니다. Homebrew로 설치한 뒤 응용 프로그램 폴더에서 GPUNotch를 실행하세요.

```sh
brew install --cask jinzer0/tap/gpunotch
```

직접 설치하려면 DMG를 열고 `GPUNotch.app`을 응용 프로그램 폴더로 옮기세요. Universal ZIP도 제공하며 두 형식 모두 Apple Silicon과 Intel Mac을 지원합니다. [GitHub Releases](https://github.com/jinzer0/GPUNotch/releases)

소스에서 실행하려면 Swift 6 이상을 제공하는 Xcode 또는 Command Line Tools를 설치한 뒤 저장소에서 다음을 실행하세요.

```sh
./scripts/package-macos.sh
open dist/GPUNotch.app
```

개발 중에는 `swift test`로 테스트를 실행할 수 있습니다. [서명·공증, GitHub Releases, Homebrew 배포 절차](docs/releasing.md)를 참고하세요.

## 서버 추가

1. Mac의 터미널에서 `ssh gpu-lab`을 실행해 접속하고, 처음 접속할 때는 서버 관리자에게 확인한 호스트 키 지문과 비교하세요. `gpu-lab`을 실제 SSH 별칭 또는 `user@host`로 바꾸세요.
2. 아래 명령으로 대화형 입력 없이 접속하고 원격 `nvidia-smi`를 실행할 수 있는지 확인하세요.

   ```sh
   ssh -o BatchMode=yes -o StrictHostKeyChecking=yes gpu-lab 'nvidia-smi'
   ```

3. 메뉴바의 GPUNotch 아이콘이나 노치에 표시된 요약을 눌러 **Add server**를 선택하세요. **Name**, **SSH host**, **Refresh interval (seconds)**를 입력한 뒤 **Save server**를 누르면 모니터링이 시작됩니다. 새로고침 주기는 기본 5초이며 2~300초 사이로 설정할 수 있습니다.

노치 가까이 커서를 옮기면 가용 GPU 요약이 나타납니다. 카메라 컷아웃 위로 커서를 올리면 대시보드가 펼쳐지고, 노치와 패널에서 벗어나면 다시 숨습니다.

사용자, 포트, 개인 키, 점프 호스트는 기존 `~/.ssh/config`에 지정한 뒤 그 별칭을 사용할 수 있습니다. GPUNotch는 시스템 OpenSSH, 기존 SSH 키·에이전트, `known_hosts`를 사용합니다. 암호나 키의 암호문을 입력해야 하는 경우에는 먼저 터미널에서 키를 에이전트에 로드하는 등 비대화형 인증을 설정하세요. 원격 Linux 서버에는 NVIDIA 드라이버와 `nvidia-smi`가 필요하며 일반 사용자 SSH 권한으로 조회할 수 있습니다.

## 화면과 알림

- 환경설정의 **Presentation**에서 **Automatic** 또는 **Menu Bar**를 선택할 수 있습니다. 자동 모드는 내장 노치가 있으면 노치에 요약을 표시합니다. 메뉴바 아이콘으로도 대시보드를 열 수 있습니다.
- **Notifications**의 **GPU becomes idle**은 사용률이 5% 이하이고 GPU를 사용하는 연산 프로세스가 없는 상태로 전환될 때 알립니다. **GPU process exits**는 원격 서버에서 확인된 프로세스 종료를 알립니다. **Process owner**를 지정하면 대소문자까지 일치하는 사용자의 프로세스 종료만 알립니다. 알림을 받으려면 **Enable notifications**에서 macOS 알림 권한을 허용하세요.
- 일시적으로 SSH 연결에 실패하면 마지막으로 조회한 값을 이전 데이터로 표시합니다. 프로세스 소유자와 종료 여부는 원격 계정이 `ps`로 확인할 수 있는 범위에 한해 표시합니다.
