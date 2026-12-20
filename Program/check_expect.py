#!/usr/bin/env python3
"""Ordered-regex matcher for console logs.

check_expect.py LOG EXPECT [EXPECT ...]: each EXPECT file holds one Python regex per line; the regexes of all
files, in order, must match lines of LOG in that order (each regex on a later line than the previous match).
Prints PASS with the match count, or FAIL with the first regex that has no match. Exit 0 only on PASS.
"""
import re
import sys


def check(lines, regexes):
    pos = 0
    for n, rx in enumerate(regexes):
        pat = re.compile(rx)
        while pos < len(lines) and not pat.search(lines[pos]):
            pos += 1
        if pos == len(lines):
            return n
        pos += 1
    return len(regexes)


def selftest():
    log = ['OpenSBI v1.8', 'noise', 'Platform Name : x', 'Linux version 6.18']
    rx = ['^OpenSBI', 'Platform Name', 'Linux version']
    assert check(log, rx) == 3
    assert check(log, ['Linux version', '^OpenSBI']) == 1  # out of order
    assert check(log, ['^OpenSBI', 'missing', 'Linux']) == 1
    print('check_expect selftest PASS')


def main():
    if sys.argv[1:] == ['--selftest']:
        return selftest()
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    with open(sys.argv[1], errors='replace') as f:
        lines = [l.rstrip('\r\n') for l in f]
    regexes = []
    for name in sys.argv[2:]:
        with open(name) as f:
            regexes += [l.rstrip('\n') for l in f if l.strip()]
    n = check(lines, regexes)
    if n == len(regexes):
        print(f'EXPECT PASS {n}/{n}')
    else:
        sys.exit(f'EXPECT FAIL {n}/{len(regexes)}: no match for /{regexes[n]}/')


if __name__ == '__main__':
    main()
