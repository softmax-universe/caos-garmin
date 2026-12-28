set -uo pipefail
export HOME=/tmp/home; mkdir -p $HOME/.Garmin
o=/tmp/o.txt
run() { echo "\$ $*" >> $o; "$@" >> $o 2>&1; echo "exit $?" >> $o; }
openssl genrsa 2048 2>/dev/null | openssl pkcs8 -topk8 -outform DER -nocrypt -out $HOME/.Garmin/developer_key.der
printf '%s\n' "curl 'https://apps.garmin.com/api/ciq-developerservices/developers/x/apps' \\" "  -b 'session=abc'" > /tmp/curl.txt
run caos-garmin-login --help
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login
echo 'reader:@=sources/music-controller/01-caos-garmin/caos/garmin-beta session=cc/abc' >> /tmp/s/garmin
run caos-garmin-login --secrets-dir /tmp/s --skip-device-login --store-curl /tmp/curl.txt
run cat /tmp/s/garmin
run cut -c1-40 /tmp/s/data/garmin.txt
run caos-garmin-login --secrets-dir /tmp/s3 --skip-device-login --reader git+https://github.com/a/b?ref=refs/heads/main\&dir=x
run cat /tmp/s3/garmin
caos put $o /cas/out
