#!/usr/bin/env python3
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""Check that tests/src/main.rt covers every hard case in proofs/Misses.antt.

Usage:
  check_misses.py
  check_misses.py MAIN_RT MISSES_ANTT

With no arguments, reads paths relative to this script. In Bazel runfiles,
pass the rootpath arguments (or rely on TEST_SRCDIR and TEST_WORKSPACE).
"""

from collections import Counter
import os
from pathlib import Path
import re
import sys

HERE = Path(__file__).resolve().parent
DEFAULT_MAIN = HERE / "src" / "main.rt"
DEFAULT_MISSES = HERE.parent / "proofs" / "Misses.antt"

FUNCTIONS = (
    "exp2",
    "sinh",
    "ln",
    "log10",
    "ln_1p",
    "asinh",
    "acosh",
    "acos",
    "atan",
)
EXPECTED_MISS_LISTS = {f"{name}_misses" for name in FUNCTIONS}

PAIR_PATTERN = r"\(\s*0x([0-9a-fA-F_]+)\s*,\s*0x([0-9a-fA-F_]+)\s*\)"
MISS_DECL_PATTERN = re.compile(
    r"\babbrev\s+pub\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*List\s+Miss\b(?!\s*→)"
)
MISS_LIST_PATTERN = re.compile(
    r"\babbrev\s+pub\s+([A-Za-z_][A-Za-z0-9_]*)\s*:\s*List\s+Miss\s*"
    r"\n?\s*\1\s*=\s*\[(.*?)\](?=[ \t]*(?:\n|$))",
    re.DOTALL,
)
MISS_BODY_PATTERN = re.compile(
    rf"\s*(?:{PAIR_PATTERN}(?:\s*,\s*{PAIR_PATTERN})*\s*,?)?\s*"
)
MISS_TOKEN_PATTERN = re.compile(r"\b[A-Za-z_][A-Za-z0-9_]*_misses\b")
MISS_DEF_NAME_PATTERN = re.compile(
    r"(?m)^[ \t]*([A-Za-z_][A-Za-z0-9_]*_misses)[ \t]*="
)
CHECK_PATTERN = re.compile(
    r"check\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*\(\s*f32::from_bits\(\s*"
    r"0x([0-9a-fA-F_]+)\s*\)\s*\)\s*,\s*f32::from_bits\(\s*"
    r"0x([0-9a-fA-F_]+)\s*\)\s*\)\s*;"
)


def hex_value(text, where):
    try:
        value = int(text.replace("_", ""), 16)
    except ValueError as error:
        raise SystemExit(f"invalid hex literal 0x{text} in {where}") from error
    if not 0 <= value <= 0xFFFFFFFF:
        raise SystemExit(f"hex literal 0x{text} is outside u32 in {where}")
    return value


def strip_antt_comments(text):
    return "\n".join(line.split("--", 1)[0] for line in text.splitlines())


def strip_rattle_comment(line):
    return line.split("//", 1)[0]


def parse_misses(text):
    text = strip_antt_comments(text)

    tokens = set(MISS_TOKEN_PATTERN.findall(text))
    if tokens != EXPECTED_MISS_LISTS:
        extra = sorted(tokens - EXPECTED_MISS_LISTS)
        missing = sorted(EXPECTED_MISS_LISTS - tokens)
        details = []
        if extra:
            details.append("unexpected _misses names: " + ", ".join(extra))
        if missing:
            details.append("missing _misses names: " + ", ".join(missing))
        raise SystemExit("; ".join(details))

    declared = MISS_DECL_PATTERN.findall(text)
    if len(declared) != len(set(declared)) or set(declared) != EXPECTED_MISS_LISTS:
        extra = sorted(set(declared) - EXPECTED_MISS_LISTS)
        missing = sorted(EXPECTED_MISS_LISTS - set(declared))
        details = []
        if extra:
            details.append("unexpected miss-list declarations: " + ", ".join(extra))
        if missing:
            details.append("missing miss-list declarations: " + ", ".join(missing))
        if len(declared) != len(set(declared)):
            details.append("duplicate miss-list declarations")
        raise SystemExit("; ".join(details))

    defined = MISS_DEF_NAME_PATTERN.findall(text)
    if len(defined) != len(set(defined)) or set(defined) != EXPECTED_MISS_LISTS:
        extra = sorted(set(defined) - EXPECTED_MISS_LISTS)
        missing = sorted(EXPECTED_MISS_LISTS - set(defined))
        details = []
        if extra:
            details.append("unexpected miss-list definitions: " + ", ".join(extra))
        if missing:
            details.append("missing miss-list definitions: " + ", ".join(missing))
        if len(defined) != len(set(defined)):
            details.append("duplicate miss-list definitions")
        raise SystemExit("; ".join(details))

    result = {}
    for match in MISS_LIST_PATTERN.finditer(text):
        name = match.group(1)
        function = name[: -len("_misses")]
        body = match.group(2)
        if not MISS_BODY_PATTERN.fullmatch(body):
            raise SystemExit(f"unparsed entry in {name}: {body.strip()!r}")
        pairs = [
            (hex_value(bits, name), hex_value(nearest, name))
            for bits, nearest in re.findall(PAIR_PATTERN, body)
        ]
        result[function] = pairs

    extra = sorted(set(result) - set(FUNCTIONS))
    if extra:
        raise SystemExit("unexpected parsed miss lists: " + ", ".join(extra))
    missing = sorted(set(FUNCTIONS) - set(result))
    if missing:
        raise SystemExit("could not parse miss lists: " + ", ".join(missing))
    return result


def extract_function_body(text, name):
    lines = text.splitlines()
    starts = [
        index
        for index, raw in enumerate(lines)
        if re.fullmatch(
            rf"fn\s+{re.escape(name)}\s*\(\s*\)\s*\{{",
            strip_rattle_comment(raw).strip(),
        )
    ]
    if not starts:
        raise SystemExit(f"function {name} not found")
    if len(starts) > 1:
        raise SystemExit(f"multiple definitions of {name}")

    start = starts[0]
    depth = 0
    body = []
    for index in range(start, len(lines)):
        code = strip_rattle_comment(lines[index])
        for char in code:
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth < 0:
                    raise SystemExit(f"unbalanced braces in {name} at line {index + 1}")
        if index > start:
            if depth == 0:
                if code.strip() != "}":
                    raise SystemExit(
                        f"unexpected text on closing line of {name} at line {index + 1}: "
                        f"{lines[index].strip()!r}"
                    )
                return body
            body.append((index + 1, lines[index]))
        elif depth == 0:
            return body
    raise SystemExit(f"unterminated function {name}")


def parse_tests(text):
    result = {name: [] for name in FUNCTIONS}
    body = extract_function_body(text, "documented_misses")
    body_lines = {line_number for line_number, _ in body}
    for line_number, raw in body:
        code = strip_rattle_comment(raw).strip()
        if not code:
            continue
        match = CHECK_PATTERN.fullmatch(code)
        if not match:
            raise SystemExit(
                f"unparsed check line {line_number} in documented_misses: {raw.strip()!r}"
            )
        function, bits, nearest = match.groups()
        if function not in FUNCTIONS:
            raise SystemExit(
                f"unexpected function {function} on line {line_number} of documented_misses"
            )
        result[function].append(
            (
                hex_value(bits, f"line {line_number}"),
                hex_value(nearest, f"line {line_number}"),
            )
        )

    main_body = extract_function_body(text, "main")
    main_statements = [strip_rattle_comment(raw).strip() for _, raw in main_body]
    if "documented_misses();" not in main_statements:
        raise SystemExit("main() does not call documented_misses()")

    for line_number, raw in enumerate(text.splitlines(), 1):
        if line_number in body_lines:
            continue
        if "from_bits" in strip_rattle_comment(raw):
            raise SystemExit(
                f"from_bits check outside documented_misses at line {line_number}: "
                f"{raw.strip()!r}"
            )
    return result


def resolve_input_path(argument):
    path = Path(argument)
    if path.exists():
        return path
    srcdir = os.environ.get("TEST_SRCDIR")
    workspace = os.environ.get("TEST_WORKSPACE")
    if srcdir and workspace:
        candidate = Path(srcdir) / workspace / path
        if candidate.exists():
            return candidate
    return path


def main(argv):
    if len(argv) == 0:
        main_path, misses_path = DEFAULT_MAIN, DEFAULT_MISSES
    elif len(argv) == 2:
        main_path = resolve_input_path(argv[0])
        misses_path = resolve_input_path(argv[1])
    else:
        raise SystemExit("usage: check_misses.py [MAIN_RT MISSES_ANTT]")

    misses = parse_misses(misses_path.read_text(encoding="utf-8"))
    tests = parse_tests(main_path.read_text(encoding="utf-8"))

    failures = []
    names = sorted(set(misses) | {name for name, pairs in tests.items() if pairs})
    for name in names:
        expected = misses.get(name, [])
        actual = tests.get(name, [])
        if Counter(actual) != Counter(expected):
            missing = list((Counter(expected) - Counter(actual)).elements())
            extra = list((Counter(actual) - Counter(expected)).elements())
            failures.append((name, expected, actual, missing, extra))

    if failures:
        for name, expected, actual, missing, extra in failures:
            print(f"{name}: expected {len(expected)} pairs, found {len(actual)}")
            for bits, nearest in missing:
                print(f"  missing: (0x{bits:08x}, 0x{nearest:08x})")
            for bits, nearest in extra:
                print(f"  extra:   (0x{bits:08x}, 0x{nearest:08x})")
        raise SystemExit(1)

    total = sum(len(pairs) for pairs in misses.values())
    print(f"OK: {total} documented misses covered across {len(misses)} functions")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
