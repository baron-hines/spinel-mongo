#!/bin/sh
# Makes the throwaway certificates the TLS lanes use, in the directory
# given: ca.pem, a CA; server.pem, a key and certificate for mongod's
# --tlsCertificateKeyFile, signed by that CA for the name localhost only
# (no IP address, so a client that connects to 127.0.0.1 sees a name it
# didn't ask for); and other-ca.pem, a CA that signed nothing here.
# Shared by test/tls_live_test.rb and its twin, oracle/tls_live.rb.
#
# Usage: sh test/support/tls_certs.sh build/live/tls-certs
set -eu
dir=$1
rm -rf "$dir"
mkdir -p "$dir"
cd "$dir"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=spinel-mongo test CA" \
  -keyout ca.key -out ca.pem 2> /dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=spinel-mongo other CA" \
  -keyout other-ca.key -out other-ca.pem 2> /dev/null
openssl req -newkey rsa:2048 -nodes -subj "/CN=localhost" \
  -keyout server.key -out server.csr 2> /dev/null
printf 'subjectAltName=DNS:localhost\n' > san.ext
openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial \
  -days 2 -extfile san.ext -out server.crt 2> /dev/null
cat server.key server.crt > server.pem
