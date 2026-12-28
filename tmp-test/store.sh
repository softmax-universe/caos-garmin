set -uo pipefail
caos get /cas/args/ciq-store
{ python3 /cas/args/ciq-store --help | head -3; echo "--- no creds"; python3 /cas/args/ciq-store upload x.iq e3d67655-4467-4dab-8376-4c0f32c9ff4f; echo "exit $?"; echo "--- bogus cookie"; CIQ_STORE_COOKIE='x=y' python3 /cas/args/ciq-store apps; echo "exit $?"; } > /tmp/o.txt 2>&1
caos put /tmp/o.txt /cas/out
