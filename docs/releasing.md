# GPUNotch 배포

## 빌드와 공증

저장소에서 `swift test`를 실행한 다음, Apple Developer ID Application 인증서 및 개인 키가 설치된 Mac에서 배포본을 빌드합니다. 공증에는 `notarytool`과 `stapler`가 필요합니다. Keychain에 공증 프로필을 처음 등록할 때는 `xcrun notarytool store-credentials gpunotch-notary`를 실행하고 안내에 따라 인증합니다. [Apple 공증 문서](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

```sh
export GPU_NOTCH_ARCH=universal
export GPU_NOTCH_VERSION=0.1.0
export GPU_NOTCH_BUILD_NUMBER=1
export GPU_NOTCH_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export GPU_NOTCH_NOTARY_PROFILE=gpunotch-notary
./scripts/package-macos.sh
```

스크립트는 두 아키텍처의 실행 파일을 합쳐 Developer ID로 서명한 뒤, ZIP을 공증 서비스에 제출합니다. 승인이 완료되면 앱에 공증 티켓을 첨부하고 최종 ZIP과 SHA-256 파일을 `dist/`에 생성합니다. 로컬 빌드에서는 서명과 공증 환경 변수를 생략하면 ad hoc 서명을 사용합니다. `GPU_NOTCH_ARCH`의 기본값은 빌드하는 Mac의 아키텍처이며 `arm64`, `x86_64`, `universal`을 명시할 수 있습니다.

## 배포본 검증

아래 명령은 실제 업로드할 ZIP을 새 디렉터리에 풀어 검사합니다. Apple Silicon과 Intel Mac에서 앱을 열어 화면 모드, SSH 조회, 알림을 확인합니다.

```sh
(
    set -e
    cd dist
    archive="GPUNotch-${GPU_NOTCH_VERSION}-macOS-universal.zip"
    shasum -a 256 -c "$archive.sha256"
    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' EXIT
    ditto -x -k "$archive" "$tmp_dir"
    app="$tmp_dir/GPUNotch.app"
    lipo -archs "$app/Contents/MacOS/GPUNotch"
    codesign --verify --strict --verbose=2 "$app"
    xcrun stapler validate "$app"
    syspolicy_check distribution "$app"
)
```

## GitHub Releases 및 Homebrew

1. 검증한 소스에 앱 버전과 같은 `v<version>` 태그를 만들고 GitHub에 푸시합니다. 해당 태그의 GitHub Release에 ZIP과 `.zip.sha256`을 첨부합니다.
2. 관리하는 Homebrew Tap 저장소의 `Casks/gpunotch.rb`에 아래 템플릿을 적용합니다. `OWNER/REPO`, 버전과 SHA-256을 실제 출시 값으로 바꿉니다. [Homebrew Cask Cookbook](https://docs.brew.sh/Cask-Cookbook)

   ```ruby
   cask "gpunotch" do
     version "0.1.0"
     sha256 "SHA256_FROM_THE_RELEASE"

     url "https://github.com/OWNER/REPO/releases/download/v#{version}/GPUNotch-#{version}-macOS-universal.zip"
     name "GPUNotch"
     desc "Monitor remote NVIDIA GPUs from the macOS notch or menu bar"
     homepage "https://github.com/OWNER/REPO"

     depends_on macos: :sonoma

     app "GPUNotch.app"
   end
   ```

3. Tap에 게시한 뒤 `brew tap OWNER/TAP`과 `brew install --cask OWNER/TAP/gpunotch`를 차례로 실행해 설치를 확인합니다. 예를 들어 Tap 저장소 이름이 `homebrew-tools`이면 `TAP`은 `tools`입니다. [Homebrew Tap 문서](https://docs.brew.sh/Taps)
