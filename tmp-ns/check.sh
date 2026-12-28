set -uo pipefail
caos get -r /cas/args/iq; caos get -r /cas/args/prg
mkdir -p /tmp/u; cd /tmp/u; unzip -o -q /cas/args/iq/t.iq || true
{ ls -R /tmp/u | head -20; echo ---; grep -rao 'Hello[^<"]*9\.9\.9' /tmp/u /cas/args/prg/t.prg | head; echo ---; grep -ao 'Hello[ -~]\{0,20\}' /cas/args/prg/t.prg | head -3; } > /tmp/r.txt 2>&1
caos put /tmp/r.txt /cas/out
