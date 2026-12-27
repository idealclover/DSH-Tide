#!/bin/sh
# Create a private, project-local key only on an explicit first build.
set -eu
cd "$(dirname "$0")/.."
umask 077
mkdir -p .signing
if [ ! -f .signing/kite.p12 ]; then
  if [ ! -f .signing/password ]; then openssl rand -hex 32 > .signing/password; fi
  keytool -genkeypair -noprompt -alias kite -keyalg RSA -keysize 3072 -validity 10000 \
    -dname 'CN=Kite Local Builds' -storetype PKCS12 -keystore .signing/kite.p12 -storepass:file .signing/password
fi
