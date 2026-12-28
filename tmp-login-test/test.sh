set -uo pipefail
export HOME=/tmp/home; mkdir -p $HOME/.Garmin
o=/tmp/o.txt
run() { echo "\$ $*" >> $o; "$@" >> $o 2>&1; echo "exit $?" >> $o; }
openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -outform DER -nocrypt -out $HOME/.Garmin/developer_key.der
printf '%s\n' "curl 'https://apps.garmin.com/api/x' \\" "  -b 'session=abc'" > /tmp/curl.txt
run caos-garmin-pack-sdk --help
run caos-garmin-pack-sdk --version banana
run caos-garmin-pack-sdk --version 0.0.1 --out /tmp
mkdir -p /tmp/p; cd /tmp/p
echo n | run caos-garmin-pack-sdk --out /tmp/p
run ls /tmp/p
cd /
run caos-garmin-login --secrets-dir /tmp/s --store-curl /tmp/curl.txt
run cat /tmp/s/garmin
run cut -c1-30 /tmp/s/data/garmin.txt
caos put $o /cas/out
