set -euo pipefail
caos get /cas/args/garmin-lib
. /cas/args/garmin-lib
unpack_sdk
caos get /cas/args/manifest; cp /cas/args/manifest /tmp/m.xml
view=$("$SDK_MANAGER" agreement view 2>&1)
echo "$view" > /tmp/view.txt
hash=$(printf '%s\n' "$view" | grep -oE '\b[0-9A-F]{32}\b' | tail -n 1)
echo "hash=$hash" >> /tmp/view.txt
"$SDK_MANAGER" agreement accept --agreement-hash="$hash" >> /tmp/view.txt 2>&1 || echo "accept failed $?" >> /tmp/view.txt
"$SDK_MANAGER" device download --manifest=/tmp/m.xml >> /tmp/view.txt 2>&1 || echo "download failed $?" >> /tmp/view.txt
ls -la $CIQ_HOME >> /tmp/view.txt
"$SDK_MANAGER" login --help >> /tmp/view.txt 2>&1 || true
caos put /tmp/view.txt /cas/out
