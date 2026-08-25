#!/usr/bin/env bash
# Launcher kept inside the package directory.
exec "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/smp" "$@"
