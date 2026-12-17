#!/usr/bin/env bash
#
# Start the built PKI in a temporary directory and verify that it answers:
#
#  1. GET /                     -> 200 with "<title>PKI</title>" (embedded web UI)
#  2. GET /api/v1/status        -> 401 (node JSON API shut to anyone not signed in)
#  3. GET /api/v1/pki/certificates -> 401 (PKI JSON API mounted and shut)
#  4. SSH on 22123              -> "SSH-2.0-..." banner
#
# Everything it writes goes to a temporary directory, so the workspace stays clean.

set -eu

dll="${1:-PKICLI/bin/Release/net11.0/cloud.charging.open.PKI.dll}"
tmp="$(mktemp -d)"
pid=""

cleanup() {
    if [ -n "$pid" ]; then
        kill "$pid" 2>/dev/null || true
        wait "$pid" 2>/dev/null || true
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT

dotnet "$dll" \
    --port      18123 \
    --ssh-port  22123 \
    --accounts  "$tmp/accounts" \
    --config    "$tmp/configuration.json" \
    --log-file  "$tmp/logs" \
    < /dev/null > "$tmp/console.log" 2>&1 &
pid=$!

# curl -w writes "000" itself when it could not connect, so nothing
# may add a value of its own behind it; and this shell runs with -e,
# so "|| true" keeps curl's exit code from ending the step. The
# ${:-000} after it is for the case where there is no curl at all.
root=000
for _ in $(seq 1 60); do
    root="$(curl -sS -o "$tmp/index.html" -w '%{http_code}' http://127.0.0.1:18123/ 2>/dev/null || true)"
    root="${root:-000}"
    if [ "$root" != 000 ]; then
        break
    fi
    # Gone rather than slow: stop waiting for it.
    kill -0 "$pid" 2>/dev/null || break
    sleep 1
done

api="$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:18123/api/v1/status 2>/dev/null || true)"
api="${api:-000}"

pki_api="$(curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:18123/api/v1/pki/certificates 2>/dev/null || true)"
pki_api="${pki_api:-000}"

# The first line the SSH server says, read while the PKI still
# runs: its version, "SSH-2.0-...". Nothing at all within five
# seconds - no server, or one that does not speak - leaves it empty.
ssh_banner="$(timeout 5 bash -c 'exec 3<>/dev/tcp/127.0.0.1/22123 && head -n 1 <&3' 2>/dev/null | tr -d '\r' || true)"

was_running=0
if kill -0 "$pid" 2>/dev/null; then
    was_running=1
fi

kill "$pid" 2>/dev/null || true
wait "$pid" 2>/dev/null || true
pid=""

echo "GET /                        -> $root"
echo "GET /api/v1/status           -> $api"
echo "GET /api/v1/pki/certificates -> $pki_api"
echo "SSH 22123                    -> ${ssh_banner:-nothing}"

# What the banner says this was built from - in every run, not only a
# red one, because a stamp that reads "unknown" or "-dirty" is worth
# seeing while everything else is green.
awk '/^  built from/ { f = 1 } f && !/^  built from/ && !/^                 / { f = 0 } f' "$tmp/console.log" || true

fault=0
if [ "$root" != 200 ]; then
    echo "The web interface did not answer."
    fault=1
elif ! grep -q "<title>PKI</title>" "$tmp/index.html"; then
    echo "Something answered, but it is not the embedded web interface."
    fault=1
fi
if [ "$api" != 401 ]; then
    echo "The JSON API answered $api where 401 was expected: it is supposed to be shut to anyone not signed in."
    fault=1
fi
if [ "$pki_api" != 401 ]; then
    echo "The PKI JSON API answered $pki_api where 401 was expected: it is supposed to be shut to anyone not signed in."
    fault=1
fi
case "$ssh_banner" in
    SSH-2.0-*) ;;
    *) echo "The SSH server did not answer on 22123."
       fault=1 ;;
esac

if [ "$fault" != 0 ]; then
    echo
    if [ "$was_running" = 1 ]; then
        echo "It was still running when it was asked."
    else
        echo "It was no longer running when it was asked."
    fi
    echo "What it said, without the first-start password:"
    grep -v -i password "$tmp/console.log" || echo "(nothing at all)"
    exit 1
fi
