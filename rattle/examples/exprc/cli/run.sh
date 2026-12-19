#!/bin/bash
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

# run.sh CLI REFERENCE: checks the expression compiler's CLI and the programs it
# writes. REFERENCE is reference.py, an independent evaluator of the language.
# The CLI exits 0 after writing a program, 1 on bad syntax, and 2 on I/O failure.
set -euo pipefail

cli=$1
reference=$2
tmp=$TEST_TMPDIR/exprc
mkdir -p "$tmp"

program=$tmp/program
input=$tmp/input
actual=$tmp/actual
expected=$tmp/expected
out=$tmp/out
err=$tmp/err
want=$tmp/want
usage=$'usage: echo 1 2 add 7 mul neg | cli > program\nIt takes signed 64-bit integers and neg, not, add, sub, mul, and, or, xor.\n'

# Writing over a copy keeps it executable, since the CLI's output does not have
# executable permission.
cp /usr/bin/true "$program"

fail() {
  echo "exprc test: $*" >&2
  exit 1
}

command -v python3 > /dev/null || fail "python3 is required"

# check_reference EXPRESSION EXPECTED: the reference evaluator must print
# EXPECTED for EXPRESSION. This anchors it to the README and to each operator.
check_reference() {
  printf '%s' "$1" > "$input"
  printf '%s\n' "$2" > "$want"
  if ! python3 "$reference" < "$input" > "$expected" 2> "$err"; then
    fail "reference evaluator rejected $(printf '%q' "$1")"
  fi
  if ! cmp -s "$want" "$expected"; then
    fail "reference evaluator printed '$(<"$expected")' for $(printf '%q' "$1"), not $2"
  fi
}

# check_expression EXPRESSION: compile EXPRESSION, run the resulting program,
# and compare its stdout and status with the independent reference evaluator.
check_expression() {
  printf '%s' "$1" > "$input"
  if ! python3 "$reference" < "$input" > "$expected" 2> "$err"; then
    fail "reference evaluator rejected valid expression $(printf '%q' "$1")"
  fi

  local status=0
  "$cli" < "$input" > "$program" 2> "$err" || status=$?
  [ "$status" -eq 0 ] || fail "cli exited $status, not 0, for $(printf '%q' "$1")"
  [ ! -s "$err" ] || fail "cli wrote to stderr for $(printf '%q' "$1"): $(<"$err")"
  [ -s "$program" ] || fail "cli wrote an empty program for $(printf '%q' "$1")"

  status=0
  "$program" > "$actual" 2> "$err" || status=$?
  [ "$status" -eq 0 ] || fail "compiled program exited $status, not 0, for $(printf '%q' "$1")"
  [ ! -s "$err" ] || fail "compiled program wrote to stderr for $(printf '%q' "$1"): $(<"$err")"
  if ! cmp -s "$expected" "$actual"; then
    fail "compiled program printed '$(<"$actual")' for $(printf '%q' "$1"), not '$(<"$expected")'"
  fi
}

# check_bad_syntax EXPRESSION: the reference evaluator and the CLI both reject
# it; the CLI exits 1, writes the usage message to stderr, and writes nothing
# to stdout.
check_bad_syntax() {
  printf '%s' "$1" > "$input"

  local status=0
  python3 "$reference" < "$input" > "$expected" 2> "$err" || status=$?
  [ "$status" -eq 1 ] || fail "reference evaluator exited $status, not 1, for invalid $(printf '%q' "$1")"
  [ ! -s "$expected" ] || fail "reference evaluator wrote output for invalid $(printf '%q' "$1")"
  [ "$(<"$err")" = "invalid expression" ] || fail "reference evaluator gave the wrong error for $(printf '%q' "$1")"

  status=0
  "$cli" < "$input" > "$out" 2> "$err" || status=$?
  [ "$status" -eq 1 ] || fail "cli exited $status, not 1, for invalid $(printf '%q' "$1")"
  [ ! -s "$out" ] || fail "cli wrote a program for invalid $(printf '%q' "$1")"
  printf '%s' "$usage" > "$want"
  if ! cmp -s "$want" "$err"; then
    fail "cli's usage message differs for $(printf '%q' "$1"): '$(<"$err")'"
  fi
}

# Anchor the reference evaluator to the README and to all supported operators.
check_reference '1 2 add 7 mul neg' '-21'
check_reference '2 3 add' '5'
check_reference '10 3 sub' '7'
check_reference '6 7 mul' '42'
check_reference '12 10 and' '8'
check_reference '12 10 or' '14'
check_reference '12 10 xor' '6'
check_reference '5 neg' '-5'
check_reference '5 not' '-6'
check_reference '9223372036854775807 1 add' '-9223372036854775808'
check_reference '-9223372036854775808 1 sub' '9223372036854775807'
check_reference '-9223372036854775808 neg' '-9223372036854775808'
check_reference '-9223372036854775808 not' '9223372036854775807'

valid=(
  # The README example, and every supported operator.
  '1 2 add 7 mul neg'
  '2 3 add'
  '10 3 sub'
  '2 7 sub'
  '6 7 mul'
  '12 10 and'
  '12 10 or'
  '12 10 xor'
  '5 neg'
  '-5 neg'
  '0 neg'
  '0 not'
  '-1 not'
  '5 not'
  # Operand order and nested expressions.
  '-7 3 add'
  '-7 -3 mul'
  '-1 -1 xor'
  '100 10 3 sub sub'
  '10 3 2 sub sub'
  '1 2 3 add mul'
  # Signed 64-bit boundaries and wrapping arithmetic.
  '9223372036854775807'
  '-9223372036854775808'
  '9223372036854775807 1 add'
  '-9223372036854775808 1 sub'
  '-9223372036854775808 neg'
  '9223372036854775807 9223372036854775807 add'
  '-9223372036854775808 -1 mul'
  '9223372036854775807 9223372036854775807 mul'
  '0 1 sub'
  '-9223372036854775808 2 mul'
  '-9223372036854775808 not'
  '9223372036854775807 not'
  '-1 0 and'
  '-1 0 or'
  '-1 0 xor'
  '-1 -1 and'
  '-1 -1 xor'
  '-1 255 and'
  '-9223372036854775808 1 or'
  '9223372036854775807 -9223372036854775808 xor'
  # Signed literal syntax.
  '+42 neg'
  '007 3 add'
  '-0'
  # Whitespace: leading, trailing, repeated, tabs, newlines, and carriage returns.
  '  1   2   add  '
  $'1\t2\nadd\r\n'
  $'1 2 add\n'
)

for expr in "${valid[@]}"; do
  check_expression "$expr"
done

# More than one read of standard input, and a longer expression.
padding=$(printf '%5000s' '')
check_expression "${padding}1 2 add 7 mul neg"
many="1 $(printf '0 add %.0s' {1..700})"
check_expression "$many"

invalid=(
  # Empty and whitespace-only input.
  ''
  ' '
  $' \t\n\r '
  # Unknown words, including unknown operators and wrong case.
  'hello'
  '1 2 frobnicate'
  '1 2 mod'
  '1 2 add extra'
  'ADD'
  '1 2add'
  # Missing operands, and extra operands left on the stack.
  'add'
  '1 add'
  'neg'
  'not'
  '1 2 add add'
  '1 2 sub sub'
  '1 2'
  '1 2 add 3'
  # Out-of-range and malformed numbers.
  '9223372036854775808'
  '-9223372036854775809'
  '18446744073709551616'
  '1.5'
  '0x10'
  '1_000'
  '+'
  '-'
  '--1'
  '+-1'
  '12x'
)

for expr in "${invalid[@]}"; do
  check_bad_syntax "$expr"
done

# Exit 2: I/O failures. Closing the output or input descriptor makes the CLI's
# write or read fail, and main returns IO_FAILED.
printf '%s' '1 2 add' > "$input"

status=0
"$cli" < "$input" 2> "$err" >&- || status=$?
[ "$status" -eq 2 ] || fail "cli exited $status, not 2, when its output is closed"
[ ! -s "$err" ] || fail "cli wrote to stderr when its output is closed: $(<"$err")"

status=0
"$cli" <&- > "$out" 2> "$err" || status=$?
[ "$status" -eq 2 ] || fail "cli exited $status, not 2, when its input is closed"
[ ! -s "$out" ] || fail "cli wrote a program when its input is closed"
[ ! -s "$err" ] || fail "cli wrote to stderr when its input is closed: $(<"$err")"
