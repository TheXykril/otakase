#!/bin/sh
# Runs a download again when it fails or stalls, so a connection that drops
# for a moment does not fail the image build.
for wait in 5 15 30 60 120; do
	timeout 900 "$@" && exit
	echo "Failed: $*. Trying again in $wait s." >&2
	sleep "$wait"
done
exec timeout 900 "$@"
