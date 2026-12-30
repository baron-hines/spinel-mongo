#!/bin/sh
# Runs lookup.rb compiled by Spinel and under CRuby against stub.rb, and
# diffs both with Ruby's Resolv::DNS, which the mongo gem uses.
#
# Usage: sh spikes/srv/run.sh [HOST]     (from the repo root)
# Needs: spinel and ruby. With HOST, also looks up a real mongodb+srv host
# through /etc/resolv.conf; that part is only reported.

OUTDIR=build/srv
HERE=spikes/srv
NAMES="srv:_mongodb._tcp.cluster0.example.net txt:cluster0.example.net
  srv:_mongodb._tcp.CLUSTER0.example.net srv:_mongodb._tcp.plain.example.net
  srv:_mongodb._tcp.big.example.net txt:split.example.net txt:two.example.net
  txt:empty.example.net txt:alias.example.net txt:nothing.example.net
  txt:missing.example.net txt:broken.example.net txt:refused.example.net
  txt:silent.example.net txt:loop.example.net
  txt:overrun.example.net"

rm -rf "$OUTDIR"
mkdir -p "$OUTDIR"
spinel -I . "$HERE/lookup.rb" -o "$OUTDIR/lookup" > "$OUTDIR/compile" 2>&1 || {
  echo "FAIL: doesn't compile (see $OUTDIR/compile)"
  exit 1
}

ruby "$HERE/stub.rb" > "$OUTDIR/port" &
stub_pid=$!
trap 'kill $stub_pid 2> /dev/null; wait $stub_pid 2> /dev/null' EXIT
tries=0
until [ -s "$OUTDIR/port" ]; do
  tries=$((tries + 1))
  [ $tries -gt 100 ] && { echo "the stub DNS server did not start" >&2; exit 2; }
  sleep 0.1
done
port=$(cat "$OUTDIR/port")

fails=0
check() {
  if diff -u "$OUTDIR/$1" "$OUTDIR/$2" > "$OUTDIR/$2.diff" 2>&1; then
    echo "ok   $2 matches $1"
  else
    echo "FAIL $2 differs from $1 (see $OUTDIR/$2.diff)"
    fails=$((fails + 1))
  fi
}

# shellcheck disable=SC2086
{
  ruby "$HERE/reference.rb" 127.0.0.1 "$port" 0.5 $NAMES > "$OUTDIR/resolv" 2> "$OUTDIR/resolv.err"
  ruby -I. "$HERE/lookup.rb" 127.0.0.1 "$port" 0.5 $NAMES > "$OUTDIR/cruby" 2> "$OUTDIR/cruby.err"
  "$OUTDIR/lookup" 127.0.0.1 "$port" 0.5 $NAMES > "$OUTDIR/compiled" 2> "$OUTDIR/compiled.err"
  # Resolv::DNS takes a record the message cuts short as whole.
  ruby -I. "$HERE/lookup.rb" 127.0.0.1 "$port" 0.5 txt:cut.example.net > /dev/null 2>> "$OUTDIR/cruby.err"
  "$OUTDIR/lookup" 127.0.0.1 "$port" 0.5 txt:cut.example.net > /dev/null 2>> "$OUTDIR/compiled.err"
}
check resolv cruby
check resolv compiled
cp "$HERE/failures.expected" "$OUTDIR/failures"
check failures cruby.err
check failures compiled.err

if [ -n "$1" ]; then
  echo "$1, through /etc/resolv.conf:"
  ruby "$HERE/reference.rb" - 53 5 "srv:_mongodb._tcp.$1" "txt:$1" > "$OUTDIR/public.resolv" 2>&1
  "$OUTDIR/lookup" - 53 5 "srv:_mongodb._tcp.$1" "txt:$1" > "$OUTDIR/public.compiled" 2>&1
  cat "$OUTDIR/public.compiled"
  cmp -s "$OUTDIR/public.resolv" "$OUTDIR/public.compiled" && echo "same as Resolv::DNS" || echo "Resolv::DNS differs (see $OUTDIR/public.resolv)"
fi
[ $fails -eq 0 ]
