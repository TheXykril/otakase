#!/usr/bin/env bash
# Builds the Samsung TV (Tizen) app into build/samsung-tv:
#
#   otakase-samsung-tv.tpk   the app, for every Samsung TV from 2021 on
#   otakase-samsung-tv.zip   the update an installed app fetches by itself
#
# Needs flutter-tizen on PATH, Tizen Studio CLI (TIZEN_SDK, default
# ~/tizen-studio) as scripts/setup-tizen-sdk.sh installs it, the .NET SDK
# and Go.
#
# TIZEN_EMULATOR=1 builds otakase-samsung-tv-emulator.tpk instead, for the
# 64-bit TV emulator of Tizen Studio's TV Extensions. That one shows no video.
#
# Signing uses the active Tizen Studio security profile. Without one, set
# TIZEN_AUTHOR_P12 + TIZEN_AUTHOR_PASSWORD to an author certificate; the
# public Tizen distributor certificate is added. On machines without a
# desktop keyring (CI), the passwords are passed to the .NET build directly.
# A TV in a home needs the package signed again with a Samsung certificate
# that names it; the installer does that.
#
# The update needs TV_UPDATE_KEY, the ed25519 private key as a PEM file. TVs
# take no update without its signature (mobilecore/tvupdate).
set -euo pipefail
app_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$app_dir"
tizen_sdk=${TIZEN_SDK:-$HOME/tizen-studio}
version=${OTAKASE_VERSION:-$(tr -d '[:space:]' < "$app_dir/../VERSION.txt")}
out="$app_dir/build/samsung-tv"

if [[ -n ${TIZEN_EMULATOR:-} ]]; then
  api=10.0
  name=otakase-samsung-tv-emulator
  arch_flags=(--target-arch x64)
  goarch=(GOARCH=amd64)
  rootstrap="$tizen_sdk/platforms/tizen-10.0/tizen/rootstraps/tizen-10.0-emulator64.core"
  # Tizen's gcc 9.2 linker can't read the 10.0 rootstrap's packed
  # relocations; its gcc 14.2 (installed with the 10.0 rootstrap) can.
  gcc="$tizen_sdk/tools/x86_64-linux-gnu-gcc-14.2/bin/x86_64-linux-gnu-gcc"
  host=x86_64-linux-gnu
else
  # 32-bit ARM, the userland of every Samsung TV. What is built for the
  # oldest TizenOS runs on all later ones.
  api=6.0
  name=otakase-samsung-tv
  arch_flags=()
  goarch=(GOARCH=arm GOARM=7)
  rootstrap="$tizen_sdk/platforms/tizen-6.0/iot-headed/rootstraps/iot-headed-6.0-device.core"
  gcc="$tizen_sdk/tools/arm-linux-gnueabi-gcc-9.2/bin/arm-linux-gnueabi-gcc"
  host=arm-linux-gnueabi
fi
if [[ ! -d $rootstrap || ! -x $gcc ]]; then
  echo "Missing $rootstrap or $gcc; run scripts/setup-tizen-sdk.sh." >&2
  exit 1
fi
mkdir -p tizen/lib
# The torrent client in Go alone, without its C and C++ parts.
(cd .. && env CGO_ENABLED=1 GOOS=linux "${goarch[@]}" \
  CC="$gcc --sysroot=$rootstrap" \
  go build -trimpath -tags purego_utp,nosqlite -ldflags='-s -w' -buildmode=c-shared \
  -o app/tizen/lib/libotakasecore.so ./mobilecore/clib)
rm -f tizen/lib/libotakasecore.h
# libass for ASS subtitles (lib/playback/ass_overlay.dart).
scripts/build-libass.sh "$gcc" "$rootstrap" "$host" tizen/lib/libotakase_ass.so

manifest=tizen/tizen-manifest.xml
original=$(cat "$manifest")
cleanup() {
  printf '%s\n' "$original" > "$manifest"
  rm -f tizen/shell-id
  if [[ -n ${tz_config:-} ]]; then
    printf '%s\n' "$tz_config_original" > "$tz_config"
  fi
  if [[ -n ${shim:-} ]]; then
    rm -rf "$shim"
  fi
}
trap cleanup EXIT

if [[ -n ${TIZEN_AUTHOR_P12:-} ]]; then
  : "${TIZEN_AUTHOR_PASSWORD:?Set TIZEN_AUTHOR_PASSWORD for TIZEN_AUTHOR_P12}"
  dist="$tizen_sdk/tools/certificate-generator/certificates/distributor"
  # The original public distributor signer expired in 2022; TVs reject it.
  tz="$tizen_sdk/tools/tizen-core/tz"
  "$tz" security-profiles remove otakase-build > /dev/null 2>&1 || true
  "$tz" security-profiles add -n otakase-build -A \
    -a "$TIZEN_AUTHOR_P12" -p "$TIZEN_AUTHOR_PASSWORD" \
    -d "$dist/tizen-distributor-signer-new.p12" -P tizenpkcs12passfordsigner \
    -C "$dist/tizen-distributor-ca-new.cer" > /dev/null
  export TIZEN_DISTRIBUTOR_PASSWORD=${TIZEN_DISTRIBUTOR_PASSWORD:-tizenpkcs12passfordsigner}
fi
if [[ -n ${TIZEN_AUTHOR_PASSWORD:-} ]]; then
  # tz reads profile passwords from the desktop keyring and hands the .NET
  # build "ERROR" when there is none. Swap in the real passwords.
  real_root=${DOTNET_ROOT:-$(dirname -- "$(readlink -f -- "$(command -v dotnet)")")}
  shim=$(mktemp -d)
  for entry in "$real_root"/*; do ln -s "$entry" "$shim/"; done
  rm "$shim/dotnet"
  cat > "$shim/dotnet" <<SHIM
#!/usr/bin/env bash
args=()
for a in "\$@"; do
  case "\$a" in
    /p:AuthorPass=*) args+=("/p:AuthorPass=\$TIZEN_AUTHOR_PASSWORD") ;;
    /p:DistributorPass=*) args+=("/p:DistributorPass=\$TIZEN_DISTRIBUTOR_PASSWORD") ;;
    *) args+=("\$a") ;;
  esac
done
exec "$real_root/dotnet" "\${args[@]}"
SHIM
  chmod +x "$shim/dotnet"
  # tz runs the dotnet named in its own config, not the one on PATH.
  tz_config="$tizen_sdk/tools/tizen-core/config.yaml"
  touch "$tz_config"
  tz_config_original=$(cat "$tz_config")
  grep -v '^dotnet_cli_path:' <<< "$tz_config_original" > "$tz_config" || true
  echo "dotnet_cli_path: $shim/dotnet" >> "$tz_config"
fi

flutter-tizen pub get
rm -rf "$out/$name".*
mkdir -p "$out"
sed -E "s/api-version=\"[^\"]+\"/api-version=\"$api\"/; s/(<manifest [^>]*)[[:space:]]version=\"[^\"]+\"/\1 version=\"${version%%-*}\"/" \
  <<< "$original" > "$manifest"
# An update runs only in the shell it was built with: the same
# flutter-tizen, TV runner, native plugins and TizenOS version.
flutter_tizen_rev=$(git -C "$(dirname -- "$(readlink -f -- "$(command -v flutter-tizen)")")/.." rev-parse HEAD)
python3 scripts/tizen-shell-id.py "$flutter_tizen_rev" "$api" > tizen/shell-id
echo "Otakase Samsung TV app $version"
flutter-tizen build tpk --release --device-profile tv "${arch_flags[@]}" \
  --dart-define OTAKASE_TIZEN=true --dart-define "OTAKASE_VERSION=$version"
cp build/tizen/tpk/com.xyverion.otakase-*.tpk "$out/$name.tpk"

if [[ -n ${TIZEN_EMULATOR:-} ]]; then
  :
elif [[ -z ${TV_UPDATE_KEY:-} ]]; then
  echo "TV_UPDATE_KEY is not set, so no update was made." >&2
else
  work=$(mktemp -d)
  root=build/tizen/tpk/tpkroot
  mkdir "$work/update"
  cp -r "$root/res/flutter_assets" "$root/lib/libapp.so" "$root/lib/libotakasecore.so" \
    "$root/lib/libotakase_ass.so" tizen/shell-id "$work/update/"
  echo "$version" > "$work/update/version"
  (cd "$work/update" && zip -q -r -X "$work/update.zip" .)
  openssl dgst -sha256 -binary -out "$work/hash" "$work/update.zip"
  openssl pkeyutl -sign -rawin -inkey "$TV_UPDATE_KEY" -in "$work/hash" -out "$work/signature"
  cat "$work/signature" "$work/update.zip" > "$out/$name.zip"
  rm -rf "$work"
fi
ls -l "$out"
