# rules/lib/garmin.sh: what the rules share, sourced by each. Bound into
# each rule as the `garmin-lib` arg (see each .caos-expr).
#
# The Connect IQ tools look for device files under ~/.Garmin/ConnectIQ, so
# HOME is fixed here and the device files go there.

export HOME=/tmp/home
# monkeyc is Java, and Java takes its home from the password database, not
# from $HOME; the worker's user has none there.
export JAVA_TOOL_OPTIONS="-Duser.home=$HOME -Djava.awt.headless=true"
CIQ_HOME=$HOME/.Garmin/ConnectIQ
# Where rules/sdk's tar unpacks: sdk/ (the Connect IQ SDK, its bin/monkeyc)
# and bin/connect-iq-sdk-manager.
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

# unpack_sdk: rules/sdk's output (the `sdk` arg) at $GARMIN_TOOLS.
unpack_sdk() {
  [ -e /cas/args/sdk ] || fail "sdk is required: rules/sdk's output"
  caos get -r /cas/args/sdk || fail "fetching sdk failed"
  mkdir -p "$GARMIN_TOOLS"
  tar -xf /cas/args/sdk/garmin-sdk.tar -C "$GARMIN_TOOLS"
  MONKEYC=$GARMIN_TOOLS/sdk/bin/monkeyc
  SDK_MANAGER=$GARMIN_TOOLS/bin/connect-iq-sdk-manager
  [ -x "$MONKEYC" ] || fail "the sdk holds no bin/monkeyc"
  export PATH="$JAVA_HOME/bin:$PATH"
}

# fetch_devices MANIFEST LOG: the device files for every product MANIFEST
# names, at $CIQ_HOME/Devices. From the `devices` arg when it is bound (a
# tree holding Devices/, and Fonts/ if wanted, as in ~/.Garmin/ConnectIQ);
# otherwise downloaded from Garmin with connect-iq-sdk-manager, which needs a
# Garmin account: `garmin-username=` and `garmin-password=` in a granted
# secret, or `sdk-manager-token-base64=` (the manager's token.json from a
# login elsewhere, for an account with two-step sign-in).
fetch_devices() {
  local manifest=$1 log=$2
  if [ -e /cas/args/devices ]; then
    caos get -r /cas/args/devices || fail "fetching devices failed"
    [ -d /cas/args/devices/Devices ] || fail "devices must be a tree holding Devices/ (as ~/.Garmin/ConnectIQ does)"
    cp -rL /cas/args/devices/. "$CIQ_HOME/"
    chmod -R u+w "$CIQ_HOME"
    return 0
  fi
  local token user pass
  token=$(secret_field sdk-manager-token-base64)
  user=$(secret_field garmin-username)
  pass=$(secret_field garmin-password)
  if [ -n "$token" ]; then
    printf '%s' "$token" | base64 -d > "$CIQ_HOME/token.json" 2>/dev/null || fail "sdk-manager-token-base64 is not base64"
    chmod 600 "$CIQ_HOME/token.json"
  elif [ -z "$user" ] || [ -z "$pass" ]; then
    fail "no device files: grant this tool a secret with garmin-username= and garmin-password= (or sdk-manager-token-base64=), or pass the device files as \`devices\` (README.md, \"Secrets\")"
  fi
  # Garmin's SDK agreement: the manager wants its current hash accepted
  # before it signs in. Accepting it here is accepting it for the account
  # owner, who granted the secret (README.md).
  local view hash
  view=$("$SDK_MANAGER" agreement view 2>&1) || { echo "$view" >&2; fail "connect-iq-sdk-manager agreement view failed"; }
  hash=$(printf '%s\n' "$view" | grep -oE '\b[0-9A-F]{32}\b' | tail -n 1)
  [ -n "$hash" ] || { echo "$view" >&2; fail "could not read the agreement's hash"; }
  run_logged "$log" "$SDK_MANAGER" agreement accept --acceptance-hash="$hash"
  if [ -z "$token" ]; then
    # Credentials through the environment, never argv.
    GARMIN_USERNAME=$user GARMIN_PASSWORD=$pass run_logged "$log" "$SDK_MANAGER" login
  fi
  run_logged "$log" "$SDK_MANAGER" device download --manifest="$manifest"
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
  mark 'fetch+copy project'

  local log=/tmp/build.log
  fetch_devices "$proj/$manifest" "$log"
  mark 'device files'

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
}
