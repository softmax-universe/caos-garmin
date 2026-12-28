# caos-garmin-login: on your own machine, write the caos secret the
# caos-garmin rules read (README.md, "Secrets"):
#   - your developer key (default ~/.Garmin/developer_key.der), which every
#     build signs with;
#   - optionally a store session for uploads: a developer dashboard request
#     copied with Copy as cURL (bash), as music-controller's scripts/ciq-upload
#     reads it;
# granted to the tools in READERS, below. The SDK and device files are not
# secrets: they are packed once with pack-sdk and pinned by hash (sdks/).
#
# Run through the root flake:
#   nix run github:softmax-universe/caos-garmin#login -- --secrets-dir DIR

# The tools the secret is granted to: for now, music-controller's curries of
# rules/app and rules/store on its master branch (its caos/README.md,
# "Garmin"). Hardcoded until there are more apps; --reader replaces them.
READERS=(
  'git+https://github.com/malcolmredheron/music-controller?ref=refs/heads/master&dir=caos/garmin-beta'
  'git+https://github.com/malcolmredheron/music-controller?ref=refs/heads/master&dir=caos/garmin-app'
)

usage() {
  cat <<EOF
Usage: caos-garmin-login --secrets-dir DIR [options]

Writes one caos secret for the caos-garmin rules:
  DIR/data/NAME.txt  its value: key=value lines (developer-key-base64,
                     store-curl-base64)
  DIR/NAME           its spec: name, value:@=, and the readers
The readers are added to an existing spec and nothing else in it changes,
so grants you add by hand (e.g. reader:@=PATH session=ID) stay. A field
this run does not gather is kept from an existing DIR/data/NAME.txt, so
--store-curl FILE alone renews the store session when it lapses. Then push
DIR with caos-cli secrets-push.

The readers, unless --reader is given:
$(printf '  %s\n' "${READERS[@]}")

  --secrets-dir DIR          your caos secrets directory (required)
  --name NAME                the secret's name (default garmin)
  --reader LOCATOR           grant this tool instead of the ones above, as a
                             git+https://...?ref=...&dir=... locator (repeatable)
  --developer-key FILE       the developer key, RSA in PKCS#8 DER
                             (default ~/.Garmin/developer_key.der, if it exists)
  --store-curl FILE          a developer dashboard request saved with Copy as
                             cURL (bash), e.g. music-controller's .ciq-upload/curl.txt
EOF
}

secrets_dir=
name=garmin
readers=()
dev_key=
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
    --developer-key) need "$1" $#; dev_key=$2; shift 2 ;;
    --developer-key=*) dev_key=${1#*=}; shift ;;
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
[ ${#readers[@]} -gt 0 ] || readers=("${READERS[@]}")
for r in "${readers[@]}"; do
  [[ $r == git+https://* ]] || { echo "caos-garmin-login: --reader takes a git+https://...?ref=...&dir=... locator, got '$r'" >&2; exit 2; }
done

value=$secrets_dir/data/$name.txt
spec=$secrets_dir/$name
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
else
  echo "developer key: none found at ~/.Garmin/developer_key.der (pass --developer-key)"
fi

# 2. The store session.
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
for f in developer-key-base64 store-curl-base64; do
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
cat <<EOF

Now push the directory (secrets-init first if it has no keys yet):
  caos-cli secrets-push --dir=$secrets_dir --server=<your caos server>
EOF
