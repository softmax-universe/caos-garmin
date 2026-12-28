# caos-garmin-pack-sdk: on your own machine, pack what monkeyc needs into one
# tarball for caos, as caos-apple packs an Apple SDK (sdks/README.md):
#   sdk/          the Connect IQ SDK for Linux (the workers are Linux), from
#                 Garmin's anonymous download
#   Devices/<id>/ every device's files, which Garmin serves only to a signed-in
#                 account: connect-iq-sdk-manager's browser sign-in
#   versions.txt  what went in
# The rules take it by its caos hash only, so every build uses the same SDK
# and the same device files, and no build signs in to Garmin.
#
# Run through the root flake:
#   nix run github:softmax-universe/caos-garmin#pack-sdk
#
# connect-iq-sdk-manager runs against a HOME of its own, so your own
# ~/.Garmin is untouched. default.nix supplies the manager.

usage() {
  cat <<EOF
Usage: caos-garmin-pack-sdk [options]

Packs the Connect IQ SDK for Linux and every device's files into
OUT/garmin-sdk-VERSION-DATE.tar.xz, then says how to send it to caos
(sdks/README.md). Signing in to Garmin opens a page in your browser.

  --version VERSION     the SDK version (default 9.3.1)
  --out DIR             where to write the tarball (default .)
  --accept-agreement    accept Garmin's SDK agreement without asking
  --keep-images         keep the devices' simulator images (monkeyc does not
                        read them; they are most of the size)
EOF
}

version=9.3.1
out=.
accept=
keep_images=
need() { [ "$2" -ge 2 ] || { echo "caos-garmin-pack-sdk: $1 needs a value" >&2; usage >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case $1 in
    --version) need "$1" $#; version=$2; shift 2 ;;
    --version=*) version=${1#*=}; shift ;;
    --out) need "$1" $#; out=$2; shift 2 ;;
    --out=*) out=${1#*=}; shift ;;
    --accept-agreement) accept=1; shift ;;
    --keep-images) keep_images=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "caos-garmin-pack-sdk: unknown argument $1" >&2; usage >&2; exit 2 ;;
  esac
done
[[ $version =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "caos-garmin-pack-sdk: --version must be an SDK version such as 9.3.1, got '$version'" >&2; exit 2; }
[ -d "$out" ] || { echo "caos-garmin-pack-sdk: no directory $out" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
tree=$work/tree
mkdir -p "$tree"

# The SDK's zip, named in Garmin's list of SDKs: looked up first, so a wrong
# --version fails before the sign-in.
base=https://developer.garmin.com/downloads/connect-iq/sdks
curl -fsSL --retry 3 -o "$work/sdks.json" "$base/sdks.json"
zip=$(jq -r --arg v "$version" 'map(select(.version == $v and .linux)) | first | .linux // empty' "$work/sdks.json")
[ -n "$zip" ] || { echo "caos-garmin-pack-sdk: Garmin lists no Linux SDK $version ($base/sdks.json)" >&2; exit 1; }
echo "SDK: $zip"

# 1. Every device's files, with Garmin's sign-in.
(
  export HOME=$work/home
  mkdir -p "$HOME"
  view=$(connect-iq-sdk-manager agreement view 2>&1) || { echo "$view" >&2; exit 1; }
  hash=$(printf '%s\n' "$view" | grep -oE '\b[0-9A-F]{32}\b' | tail -n 1)
  [ -n "$hash" ] || { echo "$view" >&2; echo "caos-garmin-pack-sdk: could not read the agreement's hash" >&2; exit 1; }
  echo
  echo "Garmin's Connect IQ SDK agreement: https://developer.garmin.com/downloads/connect-iq/sdks/agreement.html"
  if [ -z "$accept" ]; then
    read -r -p "Accept it? [y/N] " answer
    [[ $answer == [yY]* ]] || { echo "caos-garmin-pack-sdk: not accepted; nothing was written" >&2; exit 1; }
  fi
  connect-iq-sdk-manager agreement accept --agreement-hash="$hash" >/dev/null
  echo
  echo "Sign in to your Garmin account in a browser at the address below."
  connect-iq-sdk-manager login
  echo
  echo "Downloading every device's files..."
  connect-iq-sdk-manager device download --download-all
)
# 2. The SDK for Linux: anonymous.
curl -fL --retry 3 --progress-bar -o "$work/sdk.zip" "$base/$zip"
zip_sha=$(sha256sum "$work/sdk.zip" | cut -d' ' -f1)
unzip -q "$work/sdk.zip" -d "$tree/sdk"
rm "$work/sdk.zip"
[ -e "$tree/sdk/bin/monkeyc" ] || { echo "caos-garmin-pack-sdk: $zip holds no bin/monkeyc" >&2; exit 1; }
chmod +x "$tree/sdk/bin/"*

devices=$work/home/.Garmin/ConnectIQ/Devices
[ -d "$devices" ] || { echo "caos-garmin-pack-sdk: the download left no Devices directory" >&2; exit 1; }
mv "$devices" "$tree/Devices"
if [ -z "$keep_images" ]; then
  find "$tree/Devices" -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.bmp' -o -iname '*.gif' \) -delete
fi
count=$(find "$tree/Devices" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')
missing=$(find "$tree/Devices" -mindepth 1 -maxdepth 1 -type d '!' -exec test -e '{}/compiler.json' ';' -print | wc -l | tr -d ' ')
[ "$count" -gt 0 ] || { echo "caos-garmin-pack-sdk: no device was downloaded" >&2; exit 1; }
[ "$missing" -eq 0 ] || { echo "caos-garmin-pack-sdk: $missing devices have no compiler.json" >&2; exit 1; }

date=$(date -u +%Y-%m-%d)
cat > "$tree/versions.txt" <<EOF
sdk-version=$version
sdk-zip=$zip
sdk-zip-sha256=$zip_sha
devices=$count
devices-downloaded=$date
simulator-images=$([ -n "$keep_images" ] && echo kept || echo removed)
connect-iq-sdk-manager=$(connect-iq-sdk-manager version 2>&1 | head -n 1)
EOF

# 3. One tarball, packed the same way wherever it is packed.
name=garmin-sdk-$version-$date.tar.xz
tarball=$out/$name
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu \
  -C "$tree" -cf - sdk Devices versions.txt | xz -T0 -6 > "$tarball.tmp"
mv "$tarball.tmp" "$tarball"
abs=$(cd "$out" && pwd)/$name

cat <<EOF

wrote $abs ($(du -h "$tarball" | cut -f1); $count devices)
$(cat "$tree/versions.txt")

Send it to caos (sdks/README.md):
  nix run github:NixOS/nixpkgs/dc5d91f840324650bac8c379428c7037a416959a#sendme -- send $abs
and give the ticket it prints to caos-std/sendme-import (or to the agent in
your caos session). The hash it returns goes in a new sdks/ entry:
  sdks/connectiq-$version-$date/.caos-expr: graft --garmin-sdk.tar.xz:hash=<hash>
Garmin's license does not allow redistributing the SDK: do not commit the
tarball anywhere.
EOF
