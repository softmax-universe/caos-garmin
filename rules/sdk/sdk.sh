# rules/sdk: download one Connect IQ SDK and connect-iq-sdk-manager.
#
# Args:
#   version          optional, the SDK version (default 9.3.1)
#   manager-version  optional, the connect-iq-sdk-manager version (default 0.8.4)
#
# Output: garmin-sdk.tar (sdk/ and bin/connect-iq-sdk-manager, which the
# other rules unpack at $GARMIN_TOOLS), sdk.log.
set -euo pipefail
RULE=sdk
caos get /cas/args/garmin-lib
. /cas/args/garmin-lib

version=$(arg version 9.3.1)
[[ $version =~ ^[0-9]+(\.[0-9]+)*$ ]] || fail "version must be an SDK version such as 9.3.1, got '$version'"
manager=$(arg manager-version 0.8.4)
[[ $manager =~ ^[0-9]+(\.[0-9]+)*$ ]] || fail "manager-version must be a version such as 0.8.4, got '$manager'"

log=/tmp/sdk.log
work=/tmp/work
mkdir -p "$work" "$GARMIN_TOOLS/bin"

# The SDK: anonymous downloads, named in Garmin's list of SDKs.
base=https://developer.garmin.com/downloads/connect-iq/sdks
run_logged "$log" curl -fsSL --retry 3 -o "$work/sdks.json" "$base/sdks.json"
zip=$(python3 - "$work/sdks.json" "$version" <<'EOF'
import json, sys
for s in json.load(open(sys.argv[1])):
    if s.get("version") == sys.argv[2] and s.get("linux"):
        print(s["linux"])
        break
EOF
)
[ -n "$zip" ] || fail "Garmin lists no Linux SDK $version ($base/sdks.json)"
echo "sdk: $zip" >> "$log"
run_logged "$log" curl -fsSL --retry 3 -o "$work/sdk.zip" "$base/$zip"
run_logged "$log" unzip -q "$work/sdk.zip" -d "$GARMIN_TOOLS/sdk"
[ -x "$GARMIN_TOOLS/sdk/bin/monkeyc" ] || chmod +x "$GARMIN_TOOLS/sdk/bin/"* 2>/dev/null || true
[ -e "$GARMIN_TOOLS/sdk/bin/monkeyc" ] || fail "the SDK zip holds no bin/monkeyc"

# connect-iq-sdk-manager (github.com/lindell/connect-iq-sdk-manager-cli),
# which fetches device files with a Garmin account.
rel=https://github.com/lindell/connect-iq-sdk-manager-cli/releases/download/v$manager
tgz=connect-iq-sdk-manager-cli_${manager}_Linux_x86_64.tar.gz
run_logged "$log" curl -fsSL --retry 3 -o "$work/$tgz" "$rel/$tgz"
run_logged "$log" curl -fsSL --retry 3 -o "$work/checksums.txt" "$rel/checksums.txt"
(cd "$work" && grep " $tgz\$" checksums.txt | sha256sum -c -) >> "$log" 2>&1 || fail "$tgz does not match its checksums.txt"
mkdir -p "$work/manager"
tar -xzf "$work/$tgz" -C "$work/manager"
install -m 755 "$work/manager/connect-iq-sdk-manager" "$GARMIN_TOOLS/bin/connect-iq-sdk-manager"

# Check both run here.
export PATH="$JAVA_HOME/bin:$PATH"
run_logged "$log" "$GARMIN_TOOLS/sdk/bin/monkeyc" --version
run_logged "$log" "$GARMIN_TOOLS/bin/connect-iq-sdk-manager" --version

out=/tmp/out
mkdir -p "$out"
tar -cf "$out/garmin-sdk.tar" -C "$GARMIN_TOOLS" sdk bin
cp "$log" "$out/sdk.log"
caos put "$out" /cas/out
