set -euo pipefail
caos get -r /cas/args/sdk
mkdir -p /tmp/x /tmp/out
ls -l /cas/args/sdk/garmin-sdk.tar.xz > /tmp/out/r.txt
tar -xJf /cas/args/sdk/garmin-sdk.tar.xz -C /tmp/x
cat /tmp/x/versions.txt >> /tmp/out/r.txt
echo "devices: $(ls /tmp/x/Devices | wc -l)" >> /tmp/out/r.txt
for d in fr965 fr265 fenix8 venu3 edge1050; do [ -f /tmp/x/Devices/$d/compiler.json ] && echo "$d yes" || echo "$d no"; done >> /tmp/out/r.txt
du -sh /tmp/x/sdk /tmp/x/Devices >> /tmp/out/r.txt
ls /tmp/x/Devices/fr965 >> /tmp/out/r.txt
caos put /tmp/out/r.txt /cas/out
