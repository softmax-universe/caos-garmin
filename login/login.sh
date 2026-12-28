# caos-garmin-login: on your own machine, gather what the caos-garmin rules
# need (README.md, "Secrets") and write it into your caos secrets directory
# as one secret:
#   - your developer key (default ~/.Garmin/developer_key.der);
#   - a Garmin login for device files: connect-iq-sdk-manager's browser
#     sign-in (two-step sign-in works), kept as its token.json;
#   - optionally a store session for uploads: a developer dashboard request
#     copied with Copy as cURL (bash), as music-controller's scripts/ciq-upload
#     reads it.
#
# Run through the root flake:
#   nix run github:softmax-universe/caos-garmin#login -- --secrets-dir DIR --reader LOCATOR
#
# connect-iq-sdk-manager runs against a HOME of its own, so your own
# ~/.Garmin/ConnectIQ is untouched and nothing is left behind but the files
# written to DIR. default.nix supplies the manager and its version.

usage() {
  cat <<EOF
Usage: caos-garmin-login --secrets-dir DIR [options]

Writes one caos secret for the caos-garmin rules:
  DIR/data/NAME.txt  its value: key=value lines (developer-key-base64,
                     sdk-manager-token-base64, store-curl-base64)
  DIR/NAME           its spec: name, value:@=, and the readers
A field this run does not gather is kept from an existing DIR/data/NAME.txt,
so run it again with only what changed (e.g. --store-curl when the store
session lapses, --skip-device-login). Then push DIR with caos-cli secrets-push.

  --secrets-dir DIR          your caos secrets directory (required)
  --name NAME                the secret's name (default garmin)
  --reader LOCATOR           a tool granted the secret, as a git+https://...&dir=...
                             locator (repeatable), e.g. an app's curry of
                             caos-garmin's rules/store on a branch
  --session-reader ID PATH   grant the tool at PATH in caos session ID (repeatable)
  --developer-key FILE       the developer key, RSA in PKCS#8 DER
                             (default ~/.Garmin/developer_key.der, if it exists)
  --skip-device-login        do not sign in for device files (keep the old token)
  --accept-agreement         accept Garmin's SDK agreement without asking
  --store-curl FILE          a developer dashboard request saved with Copy as
                             cURL (bash), e.g. music-controller's .ciq-upload/curl.txt
Readers are added to an existing spec; nothing else in it changes.
EOF
}

secrets_dir=
name=garmin
readers=()
session_readers=()
dev_key=
dev_key_given=
skip_device=
accept=
store_curl=
need() { [ "$2" -ge 2 ] || { echo "caos-garmin-login: $1 needs a value" >&2; usage >&2; exit 2; }; }
while [ $# -gt 0 ]; do
  case $1 in
    --secrets-dir) need "$1" $#; secrets_dir=$2; shift 2 ;;
    --secrets-dir=*) secrets_dir=${1#*=}; shift ;;
    --name) need "$1" $#; name=$2; shift 2 ;;
    --name=*) name=${1#*=}; shift ;;
    --reader) need "$1" $#; readers+=("$2"); shift 2 ;;
    --reader=*) readers+=("${1#*=}"); shift ;;
    --session-reader)
      [ $# -ge 3 ] || { echo "caos-garmin-login: --session-reader needs a session id and a path" >&2; exit 2; }
      session_readers+=("$3 session=$2"); shift 3 ;;
    --developer-key) need "$1" $#; dev_key=$2; dev_key_given=1; shift 2 ;;
    --developer-key=*) dev_key=${1#*=}; dev_key_given=1; shift ;;
    --skip-device-login) skip_device=1; shift ;;
    --accept-agreement) accept=1; shift ;;
    --store-curl) need "$1" $#; store_curl=$2; shift 2 ;;
    --store-curl=*) store_curl=${1#*=}; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "caos-garmin-login: unknown argument $1" >&2; usage >&2; exit 2 ;;
  esac
done
if [ -z "$secrets_dir" ]; then
  echo "caos-garmin-login: --secrets-dir is required: the directory of your caos secrets" >&2
  usage >&2
  exit 2
fi
[[ $name =~ ^[A-Za-z0-9._-]+$ ]] || { echo "caos-garmin-login: --name must be a file name, got '$name'" >&2; exit 2; }
for r in "${readers[@]}"; do
  [[ $r == git+https://* ]] || { echo "caos-garmin-login: --reader takes a git+https://...?ref=...&dir=... locator, got '$r'" >&2; exit 2; }
done

value=$secrets_dir/data/$name.txt
spec=$secrets_dir/$name
if [ ! -e "$spec" ] && [ ${#readers[@]} -eq 0 ] && [ ${#session_readers[@]} -eq 0 ]; then
  echo "caos-garmin-login: $spec is new, so name at least one tool to grant it to: --reader or --session-reader" >&2
  exit 2
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
declare -A fields=()

# 1. The developer key.
if [ -z "$dev_key" ] && [ -f "$HOME/.Garmin/developer_key.der" ]; then
  dev_key=$HOME/.Garmin/developer_key.der
fi
if [ -n "$dev_key" ]; then
  [ -f "$dev_key" ] || { echo "caos-garmin-login: no developer key at $dev_key" >&2; exit 1; }
  if ! openssl pkey -inform DER -in "$dev_key" -noout 2>/dev/null; then
    echo "caos-garmin-login: $dev_key is not a private key in DER (monkeyc wants RSA, PKCS#8 DER)" >&2
    exit 1
  fi
  fields[developer-key-base64]=$(base64 < "$dev_key" | tr -d '\n')
  echo "developer key: $dev_key"
elif [ -n "$dev_key_given" ]; then
  exit 1
else
  echo "developer key: none found at ~/.Garmin/developer_key.der (pass --developer-key)"
fi

# 2. Device files: connect-iq-sdk-manager's own sign-in, in a HOME of its own.
if [ -z "$skip_device" ]; then
  (
    export HOME=$work/home
    mkdir -p "$HOME"
    view=$(connect-iq-sdk-manager agreement view 2>&1) || { echo "$view" >&2; exit 1; }
    hash=$(printf '%s\n' "$view" | grep -oE '\b[0-9A-F]{32}\b' | tail -n 1)
    [ -n "$hash" ] || { echo "$view" >&2; echo "caos-garmin-login: could not read the agreement's hash" >&2; exit 1; }
    echo
    echo "Garmin's Connect IQ SDK agreement: https://developer.garmin.com/downloads/connect-iq/sdks/agreement.html"
    echo "The caos-garmin rules accept it for your account before each device download."
    if [ -z "$accept" ]; then
      read -r -p "Accept it? [y/N] " answer
      [[ $answer == [yY]* ]] || { echo "caos-garmin-login: not accepted; nothing was written" >&2; exit 1; }
    fi
    connect-iq-sdk-manager agreement accept --agreement-hash="$hash" >/dev/null
    echo
    echo "Sign in to your Garmin account in a browser at the address below."
    connect-iq-sdk-manager login
  )
  token=$work/home/.Garmin/ConnectIQ/token.json
  [ -s "$token" ] || { echo "caos-garmin-login: the sign-in left no token.json; nothing was written" >&2; exit 1; }
  jq -e '.refreshToken | length > 0' "$token" >/dev/null \
    || { echo "caos-garmin-login: the sign-in has no refresh token; nothing was written" >&2; exit 1; }
  fields[sdk-manager-token-base64]=$(base64 < "$token" | tr -d '\n')
  echo "device files: signed in; the login lasts until $(jq -r '.refreshTokenExpiresIn' "$token")"
fi

# 3. The store session.
if [ -n "$store_curl" ]; then
  [ -f "$store_curl" ] || { echo "caos-garmin-login: no file $store_curl" >&2; exit 1; }
  if ! grep -q 'apps.garmin.com' "$store_curl" || ! grep -qiE "(-b|--cookie|cookie:)" "$store_curl"; then
    echo "caos-garmin-login: $store_curl is not a dashboard request with a cookie (Copy as cURL (bash) on apps.garmin.com)" >&2
    exit 1
  fi
  if awk 'length == 4095 { found = 1 } END { exit !found }' "$store_curl"; then
    echo "caos-garmin-login: $store_curl has a line of exactly 4095 characters: a terminal paste cut it. Save it with wl-paste or xclip instead" >&2
    exit 1
  fi
  fields[store-curl-base64]=$(base64 < "$store_curl" | tr -d '\n')
  echo "store: the session in $store_curl (it lasts about two weeks)"
fi

# Keep the fields this run did not gather.
if [ -f "$value" ]; then
  while IFS= read -r line; do
    k=${line%%=*}
    if [ -z "$k" ] || [ "$k" = "$line" ]; then continue; fi
    if [ -z "${fields[$k]+x}" ]; then fields[$k]=${line#*=}; fi
  done < "$value"
fi
if [ ${#fields[@]} -eq 0 ]; then
  echo "caos-garmin-login: nothing to write" >&2
  exit 1
fi

# data/: where value files sit, out of the top level, which secrets-push reads
# as specs. Made private only if this creates it.
if [ ! -d "$secrets_dir/data" ]; then
  mkdir -p "$secrets_dir/data"
  chmod 700 "$secrets_dir/data"
fi
(
  umask 077
  for k in "${!fields[@]}"; do printf '%s=%s\n' "$k" "${fields[$k]}"; done | sort > "$value.tmp"
  mv "$value.tmp" "$value"
)
echo
echo "wrote $value: $(cut -d= -f1 "$value" | tr '\n' ' ')"
for f in developer-key-base64 sdk-manager-token-base64 store-curl-base64; do
  [ -n "${fields[$f]+x}" ] || echo "  without $f"
done

if [ ! -e "$spec" ]; then
  (umask 077 && printf 'name=%s\nvalue:@=data/%s.txt\n' "$name" "$name" > "$spec")
  echo "wrote $spec"
else
  echo "kept $spec"
fi
for r in "${readers[@]}"; do
  line="reader:@@=$r"
  grep -qxF "$line" "$spec" || { printf '%s\n' "$line" >> "$spec"; echo "  added $line"; }
done
for r in "${session_readers[@]}"; do
  line="reader:@=$r"
  grep -qxF "$line" "$spec" || { printf '%s\n' "$line" >> "$spec"; echo "  added $line"; }
done
cat <<EOF

Now push the directory (secrets-init first if it has no keys yet):
  caos-cli secrets-push --dir=$secrets_dir --server=<your caos server>
EOF
