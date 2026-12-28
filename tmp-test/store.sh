set -uo pipefail
caos get /cas/args/ciq-store
C=$(printf '%s\n' "curl 'https://apps.garmin.com/api/ciq-developerservices/developers/0b1c2d3e-0000-4000-8000-000000000001/apps?locale=en_US' \\" "  -H 'accept: application/json' \\" "  -H 'x-garmin-test: 1' \\" "  -b 'session=abc; other=def'")
{ echo "--- bogus curl"; CIQ_STORE_CURL="$C" python3 /cas/args/ciq-store apps; echo "exit $?"; } > /tmp/o.txt 2>&1
caos put /tmp/o.txt /cas/out
