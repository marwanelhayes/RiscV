#!/usr/bin/env python3
"""Align SystemVerilog declarations and trailing comments, whitespace only.

  python3 Scripts/align_sv.py            # every .sv/.svh under Design/ and Verification/
  python3 Scripts/align_sv.py a.sv b.sv  # just these
  python3 Scripts/align_sv.py --tabs ... # indent and align with tabs (tab stop TW)
  python3 Scripts/align_sv.py --test     # self-check

Declaration groups (parameter/localparam, input/output/inout, logic/wire/...
lines at one indent) get columns: direction | type | packed range | name | rest.
A blank line ends a group unless the previous declaration ends in ',' (port and
parameter lists stay one group). Trailing // comments of a group, or of a run of
adjacent code lines, go to one column. A file is written only if its token
stream is unchanged.
"""
import pathlib, re, sys

CAP = 100   # lines with longer code keep their own comment gap (not dragged right)
TW = 4      # tab stop width for --tabs
TABS = False
NET = r'(?:logic|wire|reg|bit|byte|int|integer|shortint|longint|real|genvar|var)'
DECL = re.compile(r'''(?P<ind>\s*)
    (?P<dir>(?:input|output|inout|parameter|localparam)\b)?\s*
    (?P<type>(?:[A-Za-z_][\w:]*\s+)*?)
    (?P<rng>(?:\[[^\]]*\]\s*)*)
    (?P<name>[A-Za-z_]\w*)\s*
    (?P<rest>(?:\[[^\]]*\]\s*)*(?:=.*|[,;].*)?)''', re.X)
TOKEN = re.compile(r'"(?:\\.|[^"\\])*"|//.*|[A-Za-z_]\w*|\d\w*|\S')


def split(line):
    """Split at the first // outside a string: (code, comment)."""
    s = False
    for i, ch in enumerate(line):
        if ch == '"' and line[i - 1:i] != '\\':
            s = not s
        elif not s and line.startswith('//', i):
            return line[:i].rstrip(), line[i:]
    return line.rstrip(), ''


def W(s):
    """Display width, tabs expanded."""
    return len(s.expandtabs(TW))


def stop(c):
    """Column c, rounded up to a tab stop in --tabs mode."""
    return -(-c // TW) * TW if TABS else c


def padto(s, col):
    """Pad s with tabs or spaces so the next text starts at display column col."""
    w = W(s)
    if w >= col:
        return s
    return s + ('\t' * ((col - w // TW * TW) // TW) if TABS else ' ' * (col - w))


def parse(code):
    if '\\' in code or code.lstrip().startswith('`'):
        return None
    m = DECL.fullmatch(code)
    if not m or not (m['dir'] or re.match(NET + r'\b', m['type'])):
        return None
    d = m.groupdict()
    d['dir'] = d['dir'] or ''
    d['type'] = ' '.join(d['type'].split())
    d['rng'] = d['rng'].strip()
    d['rest'] = re.sub(r'^=\s*', '= ', d['rest'])
    d['cls'] = 'port' if d['dir'] in ('input', 'output', 'inout') else 'param' if d['dir'] else 'net'
    return d


def align_comments(rows, lines, codes, comments, ocol, gap):
    rows = [i for i in rows if comments[i] and codes[i]]
    if len(rows) < 2:
        return
    near = [i for i in rows if W(codes[i]) <= CAP] or rows
    cols = [ocol[i] for i in near]
    col = stop(max(max(W(codes[i]) for i in near) + 1, min(cols, key=lambda c: (-cols.count(c), c))))
    for i in rows:
        sep = padto(codes[i], col) if i in near else codes[i] + ('\t' if TABS else ' ' * gap[i])
        lines[i] = sep + comments[i]


def align(text):
    lines = text.split('\n')
    if TABS:
        in_str = False                               # a string literal runs on from the line above
        for i, ln in enumerate(lines):
            lead = ln[:len(ln) - len(ln.lstrip(' \t'))]
            if ln.strip() and not in_str:
                lines[i] = '\t' * (W(lead) // TW) + ' ' * (W(lead) % TW) + ln[len(lead):]
            in_str ^= len(re.findall(r'(?<!\\)"', split(ln)[0] if not in_str else ln)) % 2 == 1
    codes, comments, decls, ocol, gap = [], [], [], [], []
    block = False
    for ln in list(lines):
        code, com = split(ln)
        skip = block or '/*' in code
        if '/*' in code and '*/' not in code[code.index('/*'):]:
            block = True
        if block and '*/' in ln:
            block = False
        codes.append(None if skip else code)
        comments.append(com)
        decls.append(None if skip else parse(code))
        ocol.append(W(ln[:len(ln) - len(com)]))
        gap.append(max(1, W(ln[:len(ln) - len(com)]) - W(code)))

    cont = [None] * len(lines)                      # continuation line -> its declaration line
    for i, d in enumerate(decls):
        depth = d and sum(map(codes[i].count, '{([')) - sum(map(codes[i].count, '})]'))
        j = i + 1
        while depth and depth > 0 and j < len(lines) and codes[j] is not None:
            cont[j], decls[j] = i, None
            depth += sum(map(codes[j].count, '{([')) - sum(map(codes[j].count, '})]'))
            j += 1

    groups, run = [], []
    for i in range(len(lines)):
        d = decls[i]
        if d and run and (d['cls'], d['ind']) == (decls[run[-1]]['cls'], decls[run[-1]]['ind']):
            run.append(i)
        elif d:
            groups.append(run); run = [i]
        elif cont[i] is not None or codes[i] == '' and (comments[i] or (run and codes[run[-1]].endswith(','))):
            continue                                 # comment-only line, or blank inside a list
        else:
            groups.append(run); run = []
    groups.append(run)
    groups = [g for g in groups if len(g) > 1]

    for g in groups:
        w = {k: max(len(decls[i][k]) for i in g) for k in ('dir', 'type', 'rng', 'name')}
        start, c = {}, W(decls[g[0]]['ind'])
        for k in ('dir', 'type', 'rng', 'name'):
            if w[k] or k == 'name':
                start[k], c = c, stop(c + w[k] + 1)
        for i in g:
            d = decls[i]
            s = d['ind']
            for k in start:
                s = padto(s, start[k]) + d[k] if d[k] else s
            s = padto(s, c) + d['rest'] if d['rest'][:1] in ('=', '[') else s + d['rest']
            delta = W(s.rstrip()) - W(codes[i])
            codes[i] = s.rstrip()
            for j in (j for j in range(i + 1, len(lines)) if cont[j] == i):   # keep continuations under the value
                lead = lines[j][:len(lines[j]) - len(lines[j].lstrip(' \t'))]
                n = max(0, W(lead) + delta)
                lines[j] = ('\t' * (n // TW) + ' ' * (n % TW) if TABS else ' ' * n) + lines[j][len(lead):]
                codes[j] = split(lines[j])[0]
            lines[i] = codes[i] + (('\t' if TABS else ' ') + comments[i] if comments[i] else '')
        align_comments(g, lines, codes, comments, ocol, gap)

    in_group = {i for g in groups for i in g}
    run = []
    for i in range(len(lines) + 1):
        if i < len(lines) and i not in in_group and codes[i] and comments[i]:
            run.append(i)
        else:
            align_comments(run, lines, codes, comments, ocol, gap); run = []
    return '\n'.join(lines)


def tokens(text):
    return [t.rstrip() if t.startswith('//') else t for t in TOKEN.findall(text)]


def main(paths):
    changed = 0
    for p in paths:
        old = p.read_bytes().decode()
        eol = '\r\n' if '\r\n' in old else '\n'
        new = align(old.replace('\r\n', '\n')).replace('\n', eol)
        if new == old:
            continue
        if tokens(new) != tokens(old):
            print(f'{p}: token stream would change, skipped')
            continue
        p.write_bytes(new.encode())
        changed += 1
    print(f'aligned {changed} of {len(paths)} files')


def test():
    src = '''module m
#(
    parameter int PA_W = 34, // width
    parameter pma_map_t MAP = 0 // map
)
(
    input logic [PA_W-1:0] PAddr, // address

    output logic Exists // exists
);
    logic [63:0] Addr; // wide
    logic InIo; // io
    ALU = 3'b011, // alu
    ALIGN   = 3'b111,      // align
endmodule
'''
    want = '''module m
#(
    parameter int       PA_W = 34, // width
    parameter pma_map_t MAP  = 0   // map
)
(
    input  logic [PA_W-1:0] PAddr, // address

    output logic            Exists // exists
);
    logic [63:0] Addr; // wide
    logic        InIo; // io
    ALU = 3'b011,     // alu
    ALIGN   = 3'b111, // align
endmodule
'''
    got = align(src)
    assert got == want, '\n' + got
    assert align(got) == got
    global TABS
    TABS = True
    tab = align(src)
    assert '\t' in tab and align(tab) == tab and tokens(tab) == tokens(src), '\n' + tab
    assert len({W(l[:l.index('//')]) for l in tab.split('\n')[2:4]}) == 1, '\n' + tab
    print('ok')


if __name__ == '__main__':
    args = sys.argv[1:]
    TABS = '--tabs' in args
    args = [a for a in args if a != '--tabs']
    if args == ['--test']:
        test()
    else:
        root = pathlib.Path(__file__).resolve().parent.parent
        files = [pathlib.Path(a) for a in args] or sorted(
            p for d in ('Design', 'Verification') for e in ('*.sv', '*.svh') for p in (root / d).rglob(e))
        main(files)
