#!/usr/bin/env python3
# Copyright 2026 Anthropic PBC
# SPDX-License-Identifier: Apache-2.0

"""An independent evaluator for the expression language of examples/exprc.

It reads postfix expression bytes from standard input, parses the same tokens
as cli/src/parse.rt, evaluates them as 64-bit wrapping words, and prints the
signed decimal result followed by a newline. It exits 1 with "invalid
expression" on stderr when the input is not a valid expression.

This is test code, not part of the compiler. It is written independently of
src/lib.rt and src/expr.rt so that the CLI and the programs it compiles can be
compared against it.
"""

import re
import sys

MASK = (1 << 64) - 1
SIGN = 1 << 63
MIN_I64 = -SIGN
MAX_I64 = SIGN - 1
SPACE = frozenset(b" \t\n\r")
NUMBER = re.compile(rb"[+-]?[0-9]+")
UNARY = {b"neg", b"not"}
BINARY = {b"add", b"sub", b"mul", b"and", b"or", b"xor"}


def tokenize(data):
    word = bytearray()
    for byte in data:
        if byte in SPACE:
            if word:
                yield bytes(word)
                word.clear()
        else:
            word.append(byte)
    if word:
        yield bytes(word)


def parse_number(word):
    if not NUMBER.fullmatch(word):
        return None
    negative = word.startswith(b"-")
    digits = word[1:] if word.startswith((b"+", b"-")) else word
    digits = digits.lstrip(b"0") or b"0"
    if len(digits) > 19:
        return None
    value = int(digits.decode("ascii"))
    if negative:
        value = -value
    if value < MIN_I64 or value > MAX_I64:
        return None
    return value


def evaluate(data):
    stack = []
    for word in tokenize(data):
        if word in UNARY:
            if len(stack) < 1:
                return None
            x = stack.pop()
            stack.append((-x) & MASK if word == b"neg" else (~x) & MASK)
        elif word in BINARY:
            if len(stack) < 2:
                return None
            right = stack.pop()
            left = stack.pop()
            if word == b"add":
                value = left + right
            elif word == b"sub":
                value = left - right
            elif word == b"mul":
                value = left * right
            elif word == b"and":
                value = left & right
            elif word == b"or":
                value = left | right
            else:
                value = left ^ right
            stack.append(value & MASK)
        else:
            value = parse_number(word)
            if value is None:
                return None
            stack.append(value & MASK)
    if len(stack) != 1:
        return None
    return stack[0]


def signed(value):
    return value - (1 << 64) if value >= SIGN else value


def main():
    value = evaluate(sys.stdin.buffer.read())
    if value is None:
        sys.stderr.buffer.write(b"invalid expression\n")
        return 1
    sys.stdout.buffer.write(f"{signed(value)}\n".encode("ascii"))
    return 0


if __name__ == "__main__":
    sys.exit(main())
