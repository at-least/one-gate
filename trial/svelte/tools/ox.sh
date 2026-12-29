#!/bin/sh
# ox.sh <held|newer> <files>…: oxlint with OneGate's configuration, a line for each finding
which=$1; shift
here=$(dirname "$(realpath "$0")")
T=${ONE_GATE_TOOLS:?the folder one-gate unpacks its tools into}
if [ "$which" = held ]; then
  export OXLINT_TSGOLINT_PATH=$T/tsgolint-7.0.2009/unpacked/package/tsgolint
  ox=$T/oxlint-1.98.0/unpacked/oxlint-x86_64-unknown-linux-gnu
else
  export OXLINT_TSGOLINT_PATH=$here/../newer/node_modules/@oxlint-tsgolint/linux-x64/tsgolint
  ox=$here/../newer/node_modules/.bin/oxlint
fi
exec "$ox" --config "${OXCONFIG:-$here/oxlint.json}" --disable-nested-config --type-aware --no-ignore --format=json "$@"
