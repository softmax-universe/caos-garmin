set -euo pipefail
caos get -r /cas/args/devices
w=/tmp/w; mkdir -p $w/tree
base=https://developer.garmin.com/downloads/connect-iq/sdks
curl -fsSL -o $w/sdks.json $base/sdks.json
zip=$(python3 -c 'import json,sys; print(next(s["linux"] for s in json.load(open(sys.argv[1])) if s.get("version")=="9.3.1"))' $w/sdks.json)
curl -fsSL -o $w/sdk.zip $base/$zip
unzip -q $w/sdk.zip -d $w/tree/sdk
chmod +x $w/tree/sdk/bin/*
cp -rL /cas/args/devices $w/tree/Devices
printf 'sdk-version=9.3.1\nsdk-zip=%s\ndevices=test fixtures\n' "$zip" > $w/tree/versions.txt
mkdir -p /tmp/out
tar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner --format=gnu -C $w/tree -cf - sdk Devices versions.txt | xz -T0 -6 > /tmp/out/garmin-sdk.tar.xz
caos put /tmp/out /cas/out
