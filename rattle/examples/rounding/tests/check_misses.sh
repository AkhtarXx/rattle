#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# check_misses.sh SCRIPT MAIN_RT MISSES_ANTT: checks that the test list covers Misses.antt.
set -euo pipefail

script=$1
main=$2
misses=$3

if [ -n "${TEST_SRCDIR:-}" ] && [ -n "${TEST_WORKSPACE:-}" ]; then
  root="$TEST_SRCDIR/$TEST_WORKSPACE"
  if [ -d "$root" ]; then
    script="$root/$script"
    main="$root/$main"
    misses="$root/$misses"
  fi
fi

exec python3 "$script" "$main" "$misses"
