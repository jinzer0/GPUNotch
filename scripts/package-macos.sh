#!/bin/bash
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: scripts/package-macos.sh

Build dist/GPUNotch.app, a ZIP, a DMG, and SHA-256 files for both downloads.

  GPU_NOTCH_ARCH            arm64, x86_64, or universal (default: host)
  GPU_NOTCH_VERSION         Marketing version, for example 0.1.0
  GPU_NOTCH_BUILD_NUMBER    Positive build number with up to four digits
  GPU_NOTCH_BUNDLE_ID       App identifier (default: io.github.gpunotch.GPUNotch)
  GPU_NOTCH_SIGN_IDENTITY   Developer ID Application name or fingerprint
  GPU_NOTCH_NOTARY_PROFILE  Existing notarytool Keychain profile
EOF
}

fail() {
    printf 'Error: %s\n' "$*" >&2
    exit 1
}

if [[ ${1:-} == --help ]]; then
    usage
    exit 0
fi
[[ $# == 0 ]] || fail "Unexpected arguments. See --help."
[[ $(uname -s) == Darwin ]] || fail "Packaging requires macOS."

cd "$(dirname "${BASH_SOURCE[0]}")/.."
root="$PWD"
plist_template="$root/packaging/Info.plist"
output_dir="$root/dist"
version=${GPU_NOTCH_VERSION:-$(plutil -extract CFBundleShortVersionString raw "$plist_template")}
build_number=${GPU_NOTCH_BUILD_NUMBER:-$(plutil -extract CFBundleVersion raw "$plist_template")}
bundle_id=${GPU_NOTCH_BUNDLE_ID:-$(plutil -extract CFBundleIdentifier raw "$plist_template")}
architecture=${GPU_NOTCH_ARCH:-$(uname -m)}
sign_identity=${GPU_NOTCH_SIGN_IDENTITY:-}
notary_profile=${GPU_NOTCH_NOTARY_PROFILE:-}

[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "Use a version such as 0.1.0."
[[ $build_number =~ ^[1-9][0-9]{0,3}$ ]] || fail "Use a build number from 1 to 9999."
[[ $bundle_id =~ ^([[:alnum:]-]+\.)+[[:alnum:]-]+$ ]] || fail "Use a reverse-DNS bundle identifier."
if [[ -n $notary_profile && -z $sign_identity ]]; then
    fail "Set GPU_NOTCH_SIGN_IDENTITY to notarize the app."
fi

icon_developer_dir=${DEVELOPER_DIR:-$(xcode-select -p)}
if [[ -z ${DEVELOPER_DIR:-} && ! -x "$icon_developer_dir/usr/bin/actool" &&
      -x /Applications/Xcode.app/Contents/Developer/usr/bin/actool ]]; then
    icon_developer_dir=/Applications/Xcode.app/Contents/Developer
fi
icon_xcode_version=$(DEVELOPER_DIR="$icon_developer_dir" xcodebuild -version 2>/dev/null || true)
layered_icon=false
if [[ $icon_xcode_version =~ ^Xcode[[:space:]]+([0-9]+) ]] && (( BASH_REMATCH[1] >= 26 )); then
    layered_icon=true
elif [[ -n $notary_profile ]]; then
    fail "Set DEVELOPER_DIR to Xcode 26 or later to compile the layered icon for notarized releases."
fi

case "$architecture" in
    arm64|x86_64) build_architectures=("$architecture") ;;
    universal) build_architectures=(arm64 x86_64) ;;
    *) fail "GPU_NOTCH_ARCH must be arm64, x86_64, or universal." ;;
esac

mkdir -p "$output_dir"
stage=$(mktemp -d "$output_dir/.package.XXXXXXXX")
lock=
cleanup() {
    if [[ -n $lock ]]; then
        unlink "$lock"
    fi
    rm -rf "$stage"
}
trap cleanup EXIT
app="$stage/GPUNotch.app"
executable="$app/Contents/MacOS/GPUNotch"
archive="GPUNotch-$version-macOS-$architecture.zip"
disk_image="GPUNotch-$version-macOS-$architecture.dmg"
resources="$app/Contents/Resources"
mkdir -p "$app/Contents/MacOS" "$resources"

binaries=()
for target in "${build_architectures[@]}"; do
    scratch_path="$root/.build/package/$target"
    swift_options=(--configuration release --scratch-path "$scratch_path" --arch "$target")
    swift build "${swift_options[@]}" --product GPUNotch
    bin_path=$(swift build "${swift_options[@]}" --show-bin-path)
    binary="$bin_path/GPUNotch"
    [[ $(lipo -archs "$binary") == "$target" ]] || fail "Expected a $target executable at $binary."
    binaries+=("$binary")
done

if [[ $architecture == universal ]]; then
    lipo -create "${binaries[@]}" -output "$executable"
else
    cp "${binaries[0]}" "$executable"
fi
chmod 755 "$executable"

plist="$app/Contents/Info.plist"
cp "$plist_template" "$plist"
plutil -replace CFBundleShortVersionString -string "$version" "$plist"
plutil -replace CFBundleVersion -string "$build_number" "$plist"
plutil -replace CFBundleIdentifier -string "$bundle_id" "$plist"
if [[ $layered_icon == true ]]; then
    icon_plist="$stage/icon-info.plist"
    minimum_macos=$(plutil -extract LSMinimumSystemVersion raw "$plist")
    DEVELOPER_DIR="$icon_developer_dir" xcrun actool "$root/packaging/GPUNotch.icon" \
        --compile "$resources" --platform macosx --minimum-deployment-target "$minimum_macos" \
        --app-icon GPUNotch --output-partial-info-plist "$icon_plist" \
        --errors --warnings --output-format human-readable-text
    icon_name=$(plutil -extract CFBundleIconName raw "$icon_plist")
    icon_file=$(plutil -extract CFBundleIconFile raw "$icon_plist")
    [[ -s "$resources/Assets.car" && -s "$resources/$icon_file.icns" ]] || \
        fail "Expected layered and compatibility icons from actool."
    plutil -insert CFBundleIconName -string "$icon_name" "$plist"
    plutil -replace CFBundleIconFile -string "$icon_file" "$plist"
else
    icon_generator="$stage/generate-app-icon"
    mkdir -p "$stage/AppIcon.iconset"
    swiftc -swift-version 6 -parse-as-library \
        "$root/Sources/GPUNotchApp/NotchedChipArtwork.swift" \
        "$root/packaging/GenerateIcon.swift" -o "$icon_generator"
    "$icon_generator" "$stage/AppIcon.iconset"
    iconutil -c icns "$stage/AppIcon.iconset" -o "$resources/AppIcon.icns"
fi
plutil -lint "$plist"

if [[ -n $sign_identity ]]; then
    codesign --force --sign "$sign_identity" --options runtime --timestamp "$app"
else
    codesign --force --sign - "$app"
fi
codesign --verify --strict --verbose=2 "$app"

notarize_and_staple() {
    local submission="$1"
    local target="$2"
    local notary_result="$stage/notary-result.json"
    if ! xcrun notarytool submit "$submission" --keychain-profile "$notary_profile" \
        --wait --output-format json > "$notary_result"; then
        cat "$notary_result" >&2
        fail "Notarization submission failed for ${submission##*/}."
    fi
    cat "$notary_result"
    [[ $(plutil -extract status raw "$notary_result") == Accepted ]] || \
        fail "Apple rejected the notarization submission for ${submission##*/}."
    xcrun stapler staple "$target"
    xcrun stapler validate "$target"
}

if [[ -n $notary_profile ]]; then
    ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/notary.zip"
    notarize_and_staple "$stage/notary.zip" "$app"
    syspolicy_check distribution "$app"
fi

ditto -c -k --sequesterRsrc --keepParent "$app" "$stage/$archive"

disk_contents="$stage/disk-contents"
mkdir "$disk_contents"
ditto "$app" "$disk_contents/GPUNotch.app"
ln -s /Applications "$disk_contents/Applications"
hdiutil create -srcfolder "$disk_contents" -volname GPUNotch -fs HFS+ -format UDZO "$stage/$disk_image"
if [[ -n $sign_identity ]]; then
    codesign --force --sign "$sign_identity" --timestamp --identifier "$bundle_id.disk-image" "$stage/$disk_image"
    codesign --verify --strict --verbose=2 "$stage/$disk_image"
fi
if [[ -n $notary_profile ]]; then
    notarize_and_staple "$stage/$disk_image" "$stage/$disk_image"
    spctl --assess --type open --context context:primary-signature --verbose "$stage/$disk_image"
fi
hdiutil verify "$stage/$disk_image"

(
    cd "$stage"
    shasum -a 256 "$archive" > "$archive.sha256"
    shasum -a 256 "$disk_image" > "$disk_image.sha256"
)

lock_path="$output_dir/.package.lock"
shlock -f "$lock_path" -p "$$" || fail "Another packaging process is writing to dist."
lock="$lock_path"
output_app="$output_dir/GPUNotch.app"
if [[ -e $output_app || -L $output_app ]]; then
    mv "$output_app" "$stage/previous.app"
fi
if ! mv "$app" "$output_app"; then
    if [[ -e $stage/previous.app || -L $stage/previous.app ]]; then
        mv "$stage/previous.app" "$output_app"
    fi
    fail "Could not move the app into dist."
fi
mv -f "$stage/$archive" "$stage/$archive.sha256" "$stage/$disk_image" "$stage/$disk_image.sha256" "$output_dir/"
printf '\nApp: %s\nZIP: %s\nDMG: %s\nSHA-256: %s and %s\n' \
    "$output_app" "$output_dir/$archive" "$output_dir/$disk_image" \
    "$output_dir/$archive.sha256" "$output_dir/$disk_image.sha256"
