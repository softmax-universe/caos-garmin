set -uo pipefail
export HOME=/tmp/home; mkdir -p $HOME/.Garmin
o=/tmp/o.txt
run() { echo "\$ $*" >> $o; "$@" >> $o 2>&1; echo "exit $?" >> $o; }
openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -outform DER -nocrypt -out $HOME/.Garmin/developer_key.der
printf '%s\n' "curl 'https://apps.garmin.com/api/ciq-developerservices/developers/x/apps' \\" "  -b 'session=abc'" > /tmp/curl.txt
echo junk > /tmp/notakey
run caos-garmin-login --help
run caos-garmin-login
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login --developer-key /tmp/notakey --reader git+https://github.com/x/y?ref=refs/heads/master\&dir=caos/garmin-beta
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login --reader git+https://github.com/x/y?ref=refs/heads/master\&dir=caos/garmin-beta --session-reader cc/abc sources/y/01/caos/garmin-beta
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login --store-curl /tmp/curl.txt --reader git+https://github.com/x/y?ref=refs/heads/master\&dir=caos/garmin-beta
run ls -la /tmp/s /tmp/s/data
run cat /tmp/s/garmin
run cut -c1-40 /tmp/s/data/garmin.txt
run connect-iq-sdk-manager version
echo n | run caos-garmin-login --secrets-dir /tmp/s2 --reader git+https://github.com/x/y?ref=refs/heads/master\&dir=d
run ls /tmp/s2
caos put $o /cas/out
