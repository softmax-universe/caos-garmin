# rules/lib/garmin.sh: what the rules share, sourced by each. Bound into
# each rule as the `garmin-lib` arg (see each .caos-expr).
#
# The Connect IQ tools look for device files under ~/.Garmin/ConnectIQ, so
# HOME is fixed here and the sdk's device files are linked there.

export HOME=/tmp/home
# monkeyc is Java, and Java takes its home from the password database, not
# from $HOME; the worker's user has none there.
export JAVA_TOOL_OPTIONS="-Duser.home=$HOME -Djava.awt.headless=true"
CIQ_HOME=$HOME/.Garmin/ConnectIQ
# Where the sdk unpacks: sdk/ (the Connect IQ SDK, its bin/monkeyc), Devices/
# and versions.txt.
GARMIN_TOOLS=/tmp/garmin
mkdir -p "$HOME" "$CIQ_HOME"

fail() { echo "${RULE:-garmin}: $*" >&2; exit 1; }

# arg NAME DEFAULT: a string arg, or DEFAULT when it is not bound.
arg() {
  if [ -e "/cas/args/$1" ]; then caos get "/cas/args/$1"; tr -d '\n' < "/cas/args/$1"; else printf '%s' "$2"; fi
}

# run_logged LOG CMD...: run CMD with its output in LOG; on failure, the
# log's tail goes to stderr and the job fails.
run_logged() {
  local log=$1; shift
  if ! "$@" >>"$log" 2>&1; then
    echo "$*: failed; the last 200 lines of its log:" >&2
    tail -n 200 "$log" >&2
    exit 1
  fi
}

# secret_field NAME: the value of the first `NAME=` line in any secret granted
# to the running tool (/secret/<name>), or nothing. A secret is a text file
# of key=value lines (README.md, "Secrets").
secret_field() {
  local f
  [ -d /secret ] || return 0
  for f in /secret/*; do
    [ -f "$f" ] || continue
    if grep -q "^$1=" "$f"; then
      sed -n "s/^$1=//p" "$f" | head -n 1 | tr -d '\r\n'
      return 0
    fi
  done
}

# unpack_sdk: the `sdk` arg, an sdks/ entry (a tree holding garmin-sdk.tar.xz,
# packed by pack-sdk: sdk/, Devices/, versions.txt), unpacked at
# $GARMIN_TOOLS, with its device files where monkeyc looks for them. One
# blob, unpacked here: fetching thousands of files from caos one by one is
# slow.
unpack_sdk() {
  [ -e /cas/args/sdk ] || fail "sdk is required: an sdks/ entry (sdks/README.md)"
  caos get -r /cas/args/sdk || fail "fetching sdk failed"
  [ -f /cas/args/sdk/garmin-sdk.tar.xz ] || fail "sdk must be a tree holding garmin-sdk.tar.xz (sdks/README.md)"
  mkdir -p "$GARMIN_TOOLS"
  tar -xJf /cas/args/sdk/garmin-sdk.tar.xz -C "$GARMIN_TOOLS" || fail "unpacking garmin-sdk.tar.xz failed"
  MONKEYC=$GARMIN_TOOLS/sdk/bin/monkeyc
  [ -x "$MONKEYC" ] || fail "the sdk holds no sdk/bin/monkeyc"
  [ -d "$GARMIN_TOOLS/Devices" ] || fail "the sdk holds no Devices/"
  ln -sfn "$GARMIN_TOOLS/Devices" "$CIQ_HOME/Devices"
  export PATH="$JAVA_HOME/bin:$PATH"
}

# check_devices MANIFEST [DEVICE]: every product MANIFEST names, and DEVICE,
# has device files in the sdk, so a missing one fails with its name rather
# than deep in monkeyc.
check_devices() {
  local manifest=$1 device=${2:-} d missing=()
  for d in $(grep -oE '<iq:product[^>]*id="[^"]+"' "$manifest" | sed -E 's/.*id="([^"]+)"/\1/') $device; do
    [ -f "$CIQ_HOME/Devices/$d/compiler.json" ] || missing+=("$d")
  done
  [ ${#missing[@]} -eq 0 ] || fail "the sdk has no device files for: ${missing[*]} (newer than the sdk? pack a new one: sdks/README.md)"
}

# developer_key FILE: the developer key (an RSA key, PKCS#8 DER) at FILE:
# the `key` arg when bound (test keys only: anyone who can read the request
# can read it), otherwise `developer-key-base64=` in a granted secret.
developer_key() {
  local out=$1 b64
  if [ -e /cas/args/key ]; then
    caos get /cas/args/key
    cp /cas/args/key "$out"
  else
    b64=$(secret_field developer-key-base64)
    [ -n "$b64" ] || fail "no developer key: grant this tool a secret with developer-key-base64= (README.md, \"Secrets\"), or pass a test key as \`key\`"
    printf '%s' "$b64" | base64 -d > "$out" 2>/dev/null || fail "developer-key-base64 is not base64"
  fi
  chmod 600 "$out"
}

# name_suffix MANIFEST SUFFIX: append SUFFIX to the app's name, the one the
# watch shows, in the copy of the project being built: the manifest's
# `name="@Strings.ID"` string, in every resource file that defines it (the
# default and each language or device override), or the manifest's literal
# name.
name_suffix() {
  local manifest=$1 suffix=$2 name id f changed=
  [[ $suffix =~ ^[A-Za-z0-9.\ _+-]+$ ]] || fail "name suffix '$suffix' has characters a name cannot carry here"
  name=$(grep -oE '<iq:application[^>]* name="[^"]*"' "$manifest" | sed -E 's/.* name="([^"]*)"/\1/')
  [ -n "$name" ] || fail "$manifest gives the app no name"
  if [[ $name =~ ^@Strings\.([A-Za-z0-9_]+)$ ]]; then
    id=${BASH_REMATCH[1]}
    while IFS= read -r f; do
      sed -i -E "s|(<string id=\"$id\"[^>]*>)([^<]*)(</string>)|\1\2$suffix\3|" "$f"
      changed=1
    done < <(grep -rlE "<string id=\"$id\"" --include='*.xml' . || true)
    [ -n "$changed" ] || fail "no resource file defines the string $id, the app's name"
  else
    sed -i -E "s|(<iq:application[^>]* name=\")([^\"]*)(\")|\1\2$suffix\3|" "$manifest"
  fi
}

# build_app OUT: build the `project` arg into OUT (a directory) as
# <name>.prg (for the `device` arg) or <name>.iq (the store package, every
# product in the manifest), with build.log and timings.txt. Sets PACKAGE to
# the file built.
build_app() {
  local out=$1
  local timings=/tmp/timings.txt last=$SECONDS
  mark() { printf '%-20s %4ds\n' "$1" $((SECONDS - last)) >> "$timings"; last=$SECONDS; }

  unpack_sdk
  mark 'unpack sdk'
  cp "$GARMIN_TOOLS/versions.txt" /tmp/versions.txt 2>/dev/null || true

  [ -e /cas/args/project ] || fail "project is required: the directory holding the manifest and the .jungle"
  caos get -r /cas/args/project || fail "fetching project failed"
  local proj=/tmp/project
  mkdir -p "$proj"
  cp -rL /cas/args/project/. "$proj/"
  chmod -R u+w "$proj"
  cd "$proj"
  rm -rf bin

  local manifest jungle app_id device name
  manifest=$(arg manifest manifest.xml)
  jungle=$(arg jungle monkey.jungle)
  app_id=$(arg app-id '')
  device=$(arg device '')
  name=$(arg name app)
  [[ $name =~ ^[A-Za-z0-9._-]+$ ]] || fail "name must be a file name such as music, got '$name'"
  [ -f "$manifest" ] || fail "project holds no $manifest"
  local j
  IFS=';' read -ra js <<< "$jungle"
  for j in "${js[@]}"; do [ -f "$j" ] || fail "project holds no $j"; done
  if [ -n "$app_id" ]; then
    # The same app under another id, e.g. a store beta (Garmin requires a
    # beta to have its own).
    [[ $app_id =~ ^[0-9a-f]{32}$ ]] || fail "app-id must be 32 hex digits, got '$app_id'"
    sed -i -E 's/(<iq:application[^>]* id=")[0-9a-fA-F-]+"/\1'"$app_id"'"/' "$manifest"
    grep -q "id=\"$app_id\"" "$manifest" || fail "could not set the app id in $manifest"
  fi
  # NAME_SUFFIX: set by rules/publish (version-in-name), or the name-suffix arg.
  [ -n "${NAME_SUFFIX:-}" ] || NAME_SUFFIX=$(arg name-suffix '')
  if [ -n "$NAME_SUFFIX" ]; then
    name_suffix "$manifest" "$NAME_SUFFIX"
  fi
  mark 'fetch+copy project'

  local log=/tmp/build.log
  check_devices "$proj/$manifest" "$device"
  mark 'check devices'

  local key=/tmp/keys/developer_key.der
  mkdir -p /tmp/keys
  chmod 700 /tmp/keys
  developer_key "$key"

  mkdir -p "$out"
  if [ -n "$device" ]; then
    [[ $device =~ ^[A-Za-z0-9_]+$ ]] || fail "device must be a device id such as fr965, got '$device'"
    PACKAGE=$out/$name.prg
    run_logged "$log" "$MONKEYC" -f "$jungle" -d "$device" -y "$key" -o "$PACKAGE"
  else
    PACKAGE=$out/$name.iq
    run_logged "$log" "$MONKEYC" -f "$jungle" -e -r -y "$key" -o "$PACKAGE"
  fi
  rm -f "$key"
  mark 'monkeyc'
  [ -s "$PACKAGE" ] || { tail -n 50 "$log" >&2; fail "monkeyc produced no $(basename "$PACKAGE")"; }
  # monkeyc leaves debug info beside the package; keep only the package.
  find "$out" -mindepth 1 ! -name "$(basename "$PACKAGE")" -exec rm -rf {} +
  cp "$log" "$out/build.log"
  cp "$timings" "$out/timings.txt"
  [ ! -f /tmp/versions.txt ] || cp /tmp/versions.txt "$out/sdk-versions.txt"
}
