# rules/build: build a Connect IQ app with monkeyc (rules/lib/garmin.sh,
# build_app, says how).
#
# Args: project, sdk, and optionally manifest, jungle, app-id, device, name,
# key (see .caos-expr's HELP).
#
# Output: <name>.prg (with `device`) or <name>.iq, build.log, timings.txt,
# sdk-versions.txt.
set -euo pipefail
RULE=build
caos get /cas/args/garmin-lib
. /cas/args/garmin-lib

out=/tmp/out
build_app "$out"
caos put "$out" /cas/out
