#!/bin/sh
# Verify the known-open soundness-record regression fixtures.
#   ./verify.sh             expect the current (open-bug) verdicts
#   ./verify.sh --after-fix expect the verdicts after the rows are cured
set -u

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)

if [ -z "${ANTT:-}" ]; then
  if [ -x "$here/../../target/release/antt" ]; then
    ANTT="$here/../../target/release/antt"
  elif [ -x "$here/../../target/release/antt.exe" ]; then
    ANTT="$here/../../target/release/antt.exe"
  elif command -v antt >/dev/null 2>&1; then
    ANTT=$(command -v antt)
  else
    echo "cannot find antt; set ANTT=/path/to/antt" >&2
    exit 2
  fi
fi
case "$ANTT" in
  /* | [A-Za-z]:*) ;;
  */*) ANTT="$(CDPATH= cd -- "$(dirname -- "$ANTT")" && pwd)/$(basename -- "$ANTT")" ;;
esac

mode=current
if [ "${1:-}" = "--after-fix" ]; then
  mode=after
elif [ $# -gt 0 ]; then
  echo "usage: $0 [--after-fix]" >&2
  exit 2
fi

failed=0
work=$(mktemp -d "${TMPDIR:-/tmp}/antt-soundness.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT HUP INT TERM

# require_sub: assert that the current check's output contains a diagnostic
# substring. Appends to `checked` for the success line.
require_sub() {
  needle=$1
  case "$out" in
    *"$needle"*) checked="${checked}${checked:+; }$needle" ;;
    *)
      echo "FAIL $name: missing diagnostic substring: $needle" >&2
      printf '%s\n' "$out" >&2
      failed=1
      bad=1
      ;;
  esac
}

check() {
  name=$1
  want_current=$2
  want_after=$3
  file=$4
  if [ "$mode" = after ]; then
    want=$want_after
  else
    want=$want_current
  fi
  dir="$work/$name"
  mkdir "$dir" || exit 2
  cp "$here/$file" "$dir/Lib.antt" || exit 2
  printf '%s\n' '{"name": "scratch", "src": "."}' > "$dir/antt-project.json"
  out=$(cd "$dir" && "$ANTT" check --no-cache Lib.antt 2>&1)
  got=$?
  bad=0
  checked=
  if [ "$got" -ne "$want" ]; then
    echo "FAIL $name: expected exit $want ($mode), got $got" >&2
    printf '%s\n' "$out" >&2
    failed=1
    return
  fi
  if [ "$mode" = after ]; then
    case "$name" in
      E145)
        require_sub 'Scope'
        require_sub 'in `x`'
        require_sub '1 rejected'
        ;;
      *)
        require_sub '0 rejected'
        ;;
    esac
  else
    case "$name" in
      E145)
        require_sub '0 rejected'
        ;;
      E101)
        require_sub 'RewriteNoOccurrence'
        require_sub 'in `bad`'
        require_sub 'permutes or repeats its variables'
        require_sub '1 rejected'
        ;;
      E115)
        require_sub 'RewriteNeedsPath'
        require_sub 'in `bare`'
        require_sub 'give `l` an argument'
        require_sub '1 rejected'
        ;;
      R55)
        require_sub 'TypeMismatch'
        require_sub 'in `combined`'
        require_sub 'take 2 m'
        require_sub 'take 2 l'
        require_sub '1 rejected'
        ;;
      R57)
        require_sub 'TypeMismatch'
        require_sub 'in `bare`'
        require_sub 'take 2 m'
        require_sub 'take 2 l'
        require_sub '1 rejected'
        ;;
    esac
  fi
  if [ "$bad" -eq 0 ]; then
    echo "ok   $name: exit $got ($mode); checked: $checked"
  fi
}

check "E145" 0 1 "E145-ShownBodyElimCaseNamesPrivateConstructor.antt"
check "E101" 1 0 "E101-SimpRepeatingLawCountedAsPermutation.antt"
check "E115" 1 0 "E115-SimpBareWhereFunctionThatTakesArguments.antt"
check "R55"  1 0 "R55-RwListAtSkipsRecursionLeftByFiredClause.antt"
check "R57"  1 0 "R57-RwMissesTakeLeftByFiredClause.antt"

exit "$failed"
