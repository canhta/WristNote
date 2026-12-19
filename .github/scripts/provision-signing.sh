#!/usr/bin/env bash
# Creates the distribution certificate and the three App Store profiles through the App Store
# Connect API and stores everything release.yml needs as GitHub encrypted secrets (ADR-0011).
# Run it from the repo root on the developer's Mac when the certificate or a profile expires
# (a year) or a bundle ID changes. Values go from files to `gh secret set` on stdin and are
# never printed.
# Usage: .github/scripts/provision-signing.sh [path/to/privates/.env]
set -euo pipefail

ENV_FILE=${1:-privates/.env}
REPO=canhta/WristNote
BUNDLE_IDS=("com.canhta.wristnote" "com.canhta.wristnote.watchkitapp" "com.canhta.wristnote.watchkitapp.widgets" "com.canhta.wristnote.liveactivity")
PROFILE_NAMES=("WristNote AppStore" "WristNote Watch App AppStore" "WristNote Widgets AppStore" "WristNote Live Activity AppStore")
PROFILE_SECRETS=(PROFILE_IOS PROFILE_WATCH PROFILE_WIDGETS PROFILE_LIVE_ACTIVITY)

# shellcheck source=/dev/null
. "$ENV_FILE"
KEY="$(dirname "$ENV_FILE")/../$ASC_KEY_PATH"
[ -f "$KEY" ] || KEY=$ASC_KEY_PATH

WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }

token() {
  local now header payload sig
  now=$(date +%s)
  header=$(printf '{"alg":"ES256","kid":"%s","typ":"JWT"}' "$ASC_KEY_ID" | b64url)
  payload=$(printf '{"iss":"%s","iat":%s,"exp":%s,"aud":"appstoreconnect-v1"}' "$ASC_ISSUER_ID" "$now" "$((now + 1200))" | b64url)
  # openssl signs in DER; a JWT needs the raw r||s, 32 bytes each.
  sig=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "$KEY" | python3 -I -c '
import sys
d = sys.stdin.buffer.read()
i = 2 if d[1] < 0x80 else 2 + (d[1] & 0x7f)
def read_int(i):
    n = d[i + 1]
    return d[i + 2:i + 2 + n], i + 2 + n
r, i = read_int(i)
s, _ = read_int(i)
sys.stdout.buffer.write(r[-32:].rjust(32, b"\0") + s[-32:].rjust(32, b"\0"))
' | b64url)
  printf '%s.%s.%s' "$header" "$payload" "$sig"
}

# asc METHOD PATH [BODY_FILE]: prints the response body, fails on an HTTP error.
asc() {
  local method=$1 path=$2 body=${3:-}
  local args=(-sS -o "$WORK/response.json" -w '%{http_code}' -X "$method" "https://api.appstoreconnect.apple.com$path" -H "Authorization: Bearer $(token)")
  [ -z "$body" ] || args+=(-H 'Content-Type: application/json' --data-binary "@$body")
  local code
  code=$(curl "${args[@]}")
  if [ "${code:0:1}" != 2 ]; then
    echo "App Store Connect API $method $path failed with HTTP $code:" >&2
    python3 -c 'import json,sys
for e in json.load(open(sys.argv[1])).get("errors", []): print(" ", e.get("code"), e.get("detail"))' "$WORK/response.json" >&2 || true
    exit 1
  fi
  cat "$WORK/response.json"
}

json() { python3 -c 'import json,sys; d=json.load(sys.stdin); print(eval(sys.argv[1]))' "$1"; }

secret() { gh secret set "$1" --repo "$REPO" >/dev/null; echo "set $1"; }

echo "Certificate"
openssl genrsa -out "$WORK/key.pem" 2048 2>/dev/null
openssl req -new -key "$WORK/key.pem" -subj "/CN=WristNote Distribution" -out "$WORK/request.csr"
python3 - "$WORK/request.csr" >"$WORK/certificate-request.json" <<'PY'
import json, sys
csr = open(sys.argv[1]).read()
print(json.dumps({"data": {"type": "certificates", "attributes": {"certificateType": "DISTRIBUTION", "csrContent": csr}}}))
PY
CERT_JSON=$(asc POST /v1/certificates "$WORK/certificate-request.json")
CERT_ID=$(json 'd["data"]["id"]' <<<"$CERT_JSON")
json 'd["data"]["attributes"]["certificateContent"]' <<<"$CERT_JSON" | base64 -d >"$WORK/certificate.cer"
openssl x509 -inform der -in "$WORK/certificate.cer" -out "$WORK/certificate.pem"
P12_PASSWORD=$(openssl rand -hex 24)
# LibreSSL writes a PKCS#12 that `security import` reads on every macOS runner.
P12_PASSWORD="$P12_PASSWORD" /usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/certificate.pem" \
  -name "Apple Distribution" -passout env:P12_PASSWORD -out "$WORK/certificate.p12"
echo "created certificate $CERT_ID"

for i in 0 1 2 3; do
  echo "Profile ${PROFILE_NAMES[$i]}"
  BUNDLE_RESOURCE=$(asc GET "/v1/bundleIds?filter%5Bidentifier%5D=${BUNDLE_IDS[$i]}&limit=200" |
    json '[b["id"] for b in d["data"] if b["attributes"]["identifier"] == "'"${BUNDLE_IDS[$i]}"'"][0]')
  asc GET "/v1/profiles?filter%5Bname%5D=${PROFILE_NAMES[$i]// /%20}&limit=200" |
    json '"\n".join(p["id"] for p in d["data"] if p["attributes"]["name"] == "'"${PROFILE_NAMES[$i]}"'")' |
    while read -r stale; do
      [ -z "$stale" ] || { asc DELETE "/v1/profiles/$stale" >/dev/null; echo "deleted stale profile $stale"; }
    done
  python3 - "${PROFILE_NAMES[$i]}" "$BUNDLE_RESOURCE" "$CERT_ID" >"$WORK/profile-request.json" <<'PY'
import json, sys
name, bundle, cert = sys.argv[1:]
print(json.dumps({"data": {
    "type": "profiles",
    "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
    "relationships": {
        "bundleId": {"data": {"type": "bundleIds", "id": bundle}},
        "certificates": {"data": [{"type": "certificates", "id": cert}]},
    },
}}))
PY
  asc POST /v1/profiles "$WORK/profile-request.json" | json 'd["data"]["attributes"]["profileContent"]' >"$WORK/profile-$i.b64"
  secret "${PROFILE_SECRETS[$i]}" <"$WORK/profile-$i.b64"
done

echo "Secrets"
base64 <"$WORK/certificate.p12" | tr -d '\n' | secret SIGNING_CERTIFICATE_P12
printf '%s' "$P12_PASSWORD" | secret SIGNING_CERTIFICATE_PASSWORD
printf '%s' "$ASC_KEY_ID" | secret ASC_KEY_ID
printf '%s' "$ASC_ISSUER_ID" | secret ASC_ISSUER_ID
secret ASC_KEY <"$KEY"
