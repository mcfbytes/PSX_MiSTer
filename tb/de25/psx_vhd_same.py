#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The DE25's copies of the core's VHDL (de25/rtl/NAME.vhd of a file rtl/NAME.vhd): VHDL has no macros here, so what the
# DE25 changes stands between "--DE25 {" and "--DE25 }", each replaced line kept there as "--DE10>LINE". With the blocks
# taken out the copy must be rtl's file to the byte, so that a merge from upstream cannot leave a copy behind.
# usage: tb/de25/psx_vhd_same.py            check
#        tb/de25/psx_vhd_same.py --show     the DE25 lines
import glob, os, sys
bad = n = 0
for c in sorted(glob.glob('de25/rtl/*.vhd')):
    u = 'rtl/' + os.path.basename(c)
    if not os.path.exists(u): continue
    n += 1; out = []; inside = False
    for l in open(c, 'rb').read().splitlines(keepends=True):
        s = l.strip()
        if s in (b'--DE25 {', b'--DE25 }'):
            if inside == (s == b'--DE25 {'): print('BAD', c, 'blocks do not pair'); bad += 1
            inside = not inside
        elif not inside: out.append(l)
        elif l.startswith(b'--DE10>'): out.append(l[7:])
        elif '--show' in sys.argv: print(c + ': ' + l.decode('latin-1').rstrip())
    ok = b''.join(out) == open(u, 'rb').read() and not inside
    bad += not ok
    print('same  ' if ok else 'BAD   ', c, 'without its DE25 blocks', 'is' if ok else 'is not', u)
print('%s tb/de25/psx_vhd_same.py (%d files)' % ('FAIL' if bad or not n else 'PASS', n))
sys.exit(1 if bad or not n else 0)
