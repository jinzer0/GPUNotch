# GPUNotch 배포

## 빌드와 공증

저장소에서 `swift test`를 실행한 다음, Xcode 26 이상과 Apple Developer ID Application 인증서 및 개인 키가 설치된 Mac에서 배포본을 빌드합니다. 공증에는 `notarytool`과 `stapler`가 필요합니다. Keychain에 공증 프로필을 처음 등록할 때는 `xcrun notarytool store-credentials gpunotch-notary`를 실행하고 안내에 따라 인증합니다. [Apple 공증 문서](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
export GPU_NOTCH_ARCH=universal
export GPU_NOTCH_VERSION=0.1.3
export GPU_NOTCH_BUILD_NUMBER=4
export GPU_NOTCH_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)'
export GPU_NOTCH_NOTARY_PROFILE=gpunotch-notary
./scripts/package-macos.sh
```

스크립트는 Universal 앱을 Developer ID로 서명하고 공증 티켓을 첨부합니다. `dist/`에는 ZIP, DMG, 각 파일의 SHA-256 체크섬을 생성합니다. DMG에는 공증된 앱과 `/Applications` 바로가기를 담고, 디스크 이미지에도 Developer ID 서명과 공증 티켓을 첨부합니다. 로컬 빌드에서 서명과 공증 환경 변수를 생략하면 앱은 ad hoc 서명을 사용합니다. `GPU_NOTCH_ARCH`의 기본값은 빌드하는 Mac의 아키텍처이며 `arm64`, `x86_64`, `universal`을 명시할 수 있습니다.

`actool`은 `packaging/GPUNotch.icon`에서 다중 레이어를 담은 `Assets.car`와 구형 macOS용 `GPUNotch.icns`를 생성합니다. Xcode 26 이상이 없는 환경에서 공증 없이 로컬 빌드할 때는 스크립트가 일반 `.icns`를 생성합니다.

## 배포본 검증

아래 명령은 업로드할 ZIP과 DMG의 체크섬을 확인하고, ZIP에서 꺼낸 앱과 DMG의 서명과 공증 티켓을 검사합니다. Apple Silicon과 Intel Mac에서 앱을 열어 화면 모드, SSH 조회, 알림을 확인합니다.

```sh
(
    set -e
    cd dist
    artifact="GPUNotch-${GPU_NOTCH_VERSION}-macOS-universal"
    shasum -a 256 -c "$artifact.zip.sha256" "$artifact.dmg.sha256"
    tmp_dir=$(mktemp -d)
    trap 'rm -rf "$tmp_dir"' EXIT
    ditto -x -k "$artifact.zip" "$tmp_dir"
    app="$tmp_dir/GPUNotch.app"
    lipo -archs "$app/Contents/MacOS/GPUNotch"
    codesign --verify --strict --verbose=2 "$app"
    xcrun stapler validate "$app"
    syspolicy_check distribution "$app"
    hdiutil verify "$artifact.dmg"
    codesign --verify --strict --verbose=2 "$artifact.dmg"
    xcrun stapler validate "$artifact.dmg"
    spctl --assess --type open --context context:primary-signature --verbose "$artifact.dmg"
)
```

## GitHub Releases 및 Homebrew

1. 검증한 소스에 앱 버전과 같은 `v<version>` 태그를 만들고 GitHub에 푸시합니다. 다음 명령으로 Universal ZIP과 DMG 및 두 체크섬을 릴리스 초안에 첨부한 뒤 정식 릴리스로 공개합니다.

   ```sh
   artifact="dist/GPUNotch-${GPU_NOTCH_VERSION}-macOS-universal"
   gh release create "v${GPU_NOTCH_VERSION}" --draft --verify-tag \
     --title "GPUNotch ${GPU_NOTCH_VERSION}" \
     "$artifact.zip" "$artifact.zip.sha256" "$artifact.dmg" "$artifact.dmg.sha256"
   ```

2. 릴리스가 공개되면 GitHub Actions가 ZIP의 SHA-256을 확인하고 Homebrew Cask의 버전과 체크섬을 갱신합니다. [워크플로 실행 내역](https://github.com/jinzer0/GPUNotch/actions/workflows/homebrew-release.yml) · [GPUNotch Homebrew tap](https://github.com/jinzer0/homebrew-tap/blob/main/Casks/gpunotch.rb)
3. Homebrew에서 tap을 갱신하고 설치 또는 업데이트를 확인합니다.

   ```sh
   brew update
   brew install --cask jinzer0/tap/gpunotch
   ```

   이미 설치했다면 `brew upgrade --cask jinzer0/tap/gpunotch`로 업데이트합니다.
