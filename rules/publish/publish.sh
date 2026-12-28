# rules/publish: build a Connect IQ app's store package (.iq) and upload it
# as a new version of an app in the Connect IQ store.
#
# Args: what rules/build takes except `device`, plus store-id and optionally
# version and version-in-name (see .caos-expr's HELP).
#
# Output: <name>.iq, build.log, timings.txt, sdk-versions.txt, upload.txt
# (the version made).
set -euo pipefail
RULE=publish
caos get /cas/args/garmin-lib
. /cas/args/garmin-lib
caos get /cas/args/ciq-store

store_id=$(arg store-id '')
[[ $store_id =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] \
  || fail "store-id is required: the app's id in the Connect IQ store (a UUID), got '$store_id'"
version=$(arg version '')
[ -z "$version" ] || [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "version must be X.Y.Z, got '$version'"
version_in_name=$(arg version-in-name '')
case $version_in_name in
  ''|false|no|0) version_in_name= ;;
  true|yes|1) version_in_name=1 ;;
  *) fail "version-in-name must be true or false, got '$version_in_name'" ;;
esac
[ ! -e /cas/args/device ] || fail "device is not for the store: the store package holds every product in the manifest"

# The store session: a dashboard session copied from a browser (the whole
# Copy-as-cURL request, or just its cookie), or a Garmin account (no
# two-step sign-in). Through the environment, never argv.
user=$(secret_field garmin-username)
pass=$(secret_field garmin-password)
cookie=$(secret_field store-cookie)
curl_b64=$(secret_field store-curl-base64)
curl_text=
if [ -n "$curl_b64" ]; then
  curl_text=$(printf '%s' "$curl_b64" | base64 -d 2>/dev/null) || fail "store-curl-base64 is not base64"
fi
[ -n "$curl_text" ] || [ -n "$cookie" ] || { [ -n "$user" ] && [ -n "$pass" ]; } \
  || fail "no store sign-in: grant this tool a secret with store-curl-base64= or store-cookie=, or garmin-username= and garmin-password= (README.md, \"Secrets\")"
store() {
  GARMIN_USERNAME=$user GARMIN_PASSWORD=$pass CIQ_STORE_COOKIE=$cookie CIQ_STORE_CURL=$curl_text \
    CIQ_DEVELOPER_ID=$(secret_field store-developer-id) \
    python3 /cas/args/ciq-store "$@"
}

# status=true: only read the app's record from the store, and build and
# upload nothing.
if [ "$(arg status '')" = true ]; then
  out=/tmp/out
  mkdir -p "$out"
  store record "$store_id" > "$out/status.txt" || fail "$(cat "$out/status.txt")"
  caos put "$out" /cas/out
  exit 0
fi

# The version first, so the build can carry it in the app's name, and a lapsed
# store session fails before the build rather than after.
if [ -z "$version" ]; then
  version=$(store next-version "$store_id") || fail "$version"
  [[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "the store gave no version: $version"
fi
if [ -n "$version_in_name" ]; then
  NAME_SUFFIX=" $version"
fi

out=/tmp/out
build_app "$out"

store upload "$PACKAGE" "$store_id" "$version" > "$out/upload.txt" \
  || fail "upload failed: $(cat "$out/upload.txt")"
cat "$out/upload.txt" >&2
caos put "$out" /cas/out
