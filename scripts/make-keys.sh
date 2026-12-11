#!/usr/bin/env bash
# Create the SurfaceOS release key (once per project).
#
#   scripts/make-keys.sh [KEYDIR]      default ~/.config/surfaceos
#
# Writes KEYDIR/ota.pem (PRIVATE: back it up, never commit it) and
# config/keys/surfaceos.x509.pem (public, committed). With the GitHub CLI
# logged in it also stores the private key as the OTA_SIGNING_KEY secret.
#
# Every installed SurfaceOS only accepts updates signed with this key. If
# it is lost, existing installs need one reinstall from a new ISO.
source "$(dirname "$0")/lib/common.sh"
KD=${1:-$HOME/.config/surfaceos}
mkdir -p "$KD" "$REPO_ROOT/config/keys"; chmod 700 "$KD"
[ -e "$KD/ota.pem" ] && die "$KD/ota.pem exists; refusing to overwrite a release key"
umask 077
openssl genrsa -out "$KD/ota.pem" 2048 2>/dev/null
openssl req -new -x509 -key "$KD/ota.pem" -days 10950 -sha256 \
	-subj "/O=SurfaceOS/CN=SurfaceOS release key" -out "$REPO_ROOT/config/keys/surfaceos.x509.pem"
chmod 644 "$REPO_ROOT/config/keys/surfaceos.x509.pem"
log "private key: $KD/ota.pem  (back this up)"
log "certificate: config/keys/surfaceos.x509.pem  (commit this)"
if command -v gh >/dev/null && gh auth status >/dev/null 2>&1; then
	gh secret set OTA_SIGNING_KEY --repo "${GITHUB_REPO:-$(cd "$REPO_ROOT" && gh repo view --json nameWithOwner -q .nameWithOwner)}" < "$KD/ota.pem" &&
		log "stored as the OTA_SIGNING_KEY repository secret"
fi
