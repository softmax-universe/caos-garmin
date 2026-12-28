# A throwaway developer key for the demo (RSA 4096, PKCS#8 DER, as monkeyc
# wants). Made once and cached; anyone can read it, which is fine for a demo
# and never for a real app's key (README.md, "Secrets").
set -euo pipefail
openssl genrsa 4096 2>/dev/null | openssl pkcs8 -topk8 -outform DER -nocrypt -out /tmp/key.der
caos put /tmp/key.der /cas/out
