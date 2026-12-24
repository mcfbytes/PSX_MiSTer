#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Elaborates de25_top, sys_top_de25 and PSX.sv (emu) as PSX_DE25.qsf builds them: its VERILOG_MACROs and the Verilog
# files of its qips, both read by de25/tools/qfiles.py, on the framework's bench stubs. psx_mister (VHDL) is a stub
# made from its entity, ascal is GHDL's netlist. Elaboration only: a compile error,
# an undeclared net, or a net PSX.sv connects to a port above its declaration fails.
# Run on a clean tree: it reads ./build_id.v before the bench's when a build left one.
# usage: tb/de25/psx_elab.sh [EXTRA_DEFINE...]
# env:   DE25_TB_OUT (default tb/out/de25); DE25_TB_IMAGE, an image with Verilator 5 when the host has none
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}
mkdir -p "$O"
if [ -z "${DE25_TB_INNER:-}" ]; then
	if command -v ghdl >/dev/null && { [ ! -f "$O/ascal_nl.v" ] || [ sys/ascal.vhd -nt "$O/ascal_nl.v" ]; }; then
		ghdl --synth --std=08 -frelaxed -Wno-hide --out=verilog -gRAMBASE=00011110000000000000000000000000 \
			-gRAMSIZE=00000000100000000000000000000000 -gN_BURST=256 -gOHRES=2048 -gN_AW=28 -gN_DW=128 -gFRAC=8 \
			-gPALETTE2=false sys/ascal.vhd -e ascal > "$O/ascal_nl.v.tmp" 2> "$O/ascal_nl.err" && mv "$O/ascal_nl.v.tmp" "$O/ascal_nl.v"
	fi
	if ! command -v verilator >/dev/null; then
		[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/psx_elab.sh: needs Verilator 5, or DE25_TB_IMAGE" >&2; exit 2; }
		exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="$O" -v "$PWD:/w" -w /w \
			"$DE25_TB_IMAGE" sh tb/de25/psx_elab.sh "$@"
	fi
fi
[ -f "$O/ascal_nl.v" ] || { echo "tb/de25/psx_elab.sh: DID NOT RUN: no $O/ascal_nl.v (GHDL on the host makes it)" >&2; exit 2; }
printf '`define BUILD_DATE "000000"' > "$O/build_id.v"

python3 -I - "$O" <<'PYEOF'
import os, re, sys
sys.path.insert(0, 'de25/tools'); import qfiles
O = sys.argv[1]
def rd(p): return open(p, errors='replace').read()
def wr(n, t): open(os.path.join(O, n), 'w').write(t)
# bench copies, as tb/de25/top.sh makes them: ddr_svc's ram_bcnt a reg, ascal's netlist
wr('ddr_svc_tb.sv', re.sub(r'^(\toutput)  \[7:0\] ram_bcnt,', r'\1 reg [7:0] ram_bcnt,', rd('sys/ddr_svc.sv'), flags=re.M))
s = rd(O + '/ascal_nl.v')
if re.search(r'^module ascal\b', s, re.M):
    s = re.sub(r"(\d+)'b[Xx]\b", r"\1'b0", re.sub(r'^module ascal\b', 'module ascal_nl', s, count=1, flags=re.M))
    wr('ascal_nl.v', s)
hdr = re.search(r'^module ascal_nl\s*\((.*?)\);', s, re.M | re.S).group(1)
ports = [(m.group(1), m.group(2) or '', m.group(3)) for m in re.finditer(r'(input|output)\s+(\[[^]]+\])?\s*(\w+)', hdr)]
wr('ascal_wrap.sv', '`timescale 1ns/1ps\nmodule ascal #(parameter RAMBASE = 0, RAMSIZE = 0, PALETTE2 = "", ADAPTIVE = "",\n'
   '  DOWNSCALE_NN = "", DOWNSCALE = "", FRAC = 0, N_BURST = 0, N_DW = 0, N_AW = 0, OHRES = 2304) (\n'
   + ',\n'.join('  %s wire %s %s' % p for p in ports) + ');\nascal_nl nl('
   + ', '.join('.%s(%s)' % (p[2], p[2]) for p in ports) + ');\nendmodule\n')

# psx_mister's Verilog stub: directions and widths from the VHDL entity, names cased as PSX.sv's instance (VHDL has none)
case = {n.lower(): n for n in re.findall(r'\.(\w+)\s*\(', re.search(r'^psx_mister\npsx\n\(.*?^\);', rd('PSX.sv'), re.M | re.S).group(0))}
t = re.sub(r'--[^\n]*', '', rd('rtl/psx_mister.vhd'))
body = re.search(r'\bentity\s+psx_mister\s+is\b(.*?)\bend\s+(?:entity|psx_mister|architecture)', t, re.I | re.S).group(1)
i = re.search(r'\bport\s*\(', body, re.I).end(); d = 1; j = i
while d:
    d += {'(': 1, ')': -1}.get(body[j], 0); j += 1
items, depth, cur = [], 0, ''
for ch in body[i:j - 1]:
    depth += {'(': 1, ')': -1}.get(ch, 0)
    if ch == ';' and depth == 0: items.append(cur); cur = ''
    else: cur += ch
items.append(cur)
P = []
for it in items:
    m = re.match(r'\s*([\w\s,]+?)\s*:\s*(in|out|inout|buffer)\s+(.*?)(?::=.*)?$', it.strip(), re.I | re.S)
    if not m: sys.exit('psx_elab: cannot read the port ' + it.strip())
    r = re.search(r'\(\s*(\d+)\s+downto\s+(\d+)\s*\)', m.group(3), re.I)
    if '(' in m.group(3) and not r: sys.exit('psx_elab: no literal width: ' + it.strip())
    for n in m.group(1).split(','):
        n = case.get(n.strip().lower(), n)
        P.append(({'in': 'input', 'out': 'output', 'buffer': 'output', 'inout': 'inout'}[m.group(2).lower()], '[%s:%s] ' % r.groups() if r else '', n.strip()))
wr('psx_mister_stub.sv', 'module psx_mister (\n' + ',\n'.join('  %s wire %s%s' % p for p in P) + ');\n'
   + ''.join('assign %s = 0;\n' % n for d, w, n in P if d == 'output') + 'endmodule\n')

# this core's IOPLL shapes in place of the framework's one-output stubs
t = rd('tb/de25/de25_stubs.sv')
for m in ('de25_pll_core', 'de25_pll_up', 'de25_pll_vid', 'de25_pll_vid_alt', 'de25_clkmux'):
    t = re.sub(r'^module %s\s*\(.*?^endmodule\n' % m, '', t, flags=re.M | re.S)
t = t.replace('`default_nettype wire', '') + '''
module de25_pll_up(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = ~rst;
endmodule
module de25_pll_core(input wire refclk, input wire rst, input wire permit_cal, output wire outclk_0, output wire outclk_1,
	output wire outclk_2, output wire outclk_3, output wire locked);
assign outclk_0 = refclk; assign outclk_1 = refclk; assign outclk_2 = refclk; assign outclk_3 = refclk;
assign locked = permit_cal & ~rst;
endmodule
module de25_pll_vid(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = ~rst;
endmodule
module de25_pll_vid_alt(input wire refclk, input wire rst, output wire outclk_0, output wire locked);
assign outclk_0 = refclk; assign locked = ~rst;
endmodule
module de25_clkmux(input wire inclk0x, input wire inclk1x, input wire clkselect, input wire ena, output wire outclk);
assign outclk = ena ? (clkselect ? inclk1x : inclk0x) : 1'b0;
endmodule
`default_nettype wire
'''
wr('de25_stubs_psx.sv', t)

# the build's Verilog files, less the RAM forms (the VHDL side's) and the ones the bench replaces
e = qfiles.parse('PSX_DE25.qsf', '.')
swap = {'sys/ddr_svc.sv': 'ddr_svc_tb.sv'}
src = ['de25_stubs_psx.sv', 'psx_mister_stub.sv', 'ascal_wrap.sv', 'ascal_nl.v']
src = [O + '/' + x for x in src] + ['tb/de25/lp4b_emif_stub.sv', 'tb/de25/hps_subsys_bfm.sv', 'tb/de25/audio_out_stub.sv']
have = set(re.findall(r'^\s*module\s+(\w+)', ''.join(rd(x) for x in src), re.M))
for x in e:
    if x.kind not in ('SYSTEMVERILOG_FILE', 'VERILOG_FILE'): continue
    f = os.path.relpath(x.value, '.')
    if f.startswith('de25/baseline') or f.endswith('ram_a5.sv'): continue
    if set(re.findall(r'^\s*module\s+(\w+)', rd(f), re.M)) & have:
        print('stubbed: ' + f); continue
    src.append(O + '/' + swap[f] if f in swap else f)
wr('psx_elab.f', '\n'.join(src) + '\n')
wr('psx_elab.defs', ' '.join('-D' + x.value for x in e if x.kind == 'VERILOG_MACRO'))
PYEOF
TXPS=$(sed -n 's/^PIX_TX_PS=\([0-9][0-9]*\)$/\1/p' de25/ip/make-ip.sh)
X=''; for d in "$@"; do X="$X -D$d"; done
# shellcheck disable=SC2046,SC2086
if ! verilator --lint-only --timing -Wno-fatal -Wno-lint -Wno-style -Wno-BLKANDNBLK -Wwarn-IMPLICIT -Wwarn-PINMISSING -Wwarn-UNDRIVEN \
		--top-module de25_top -DDE25_PIX_TX_PS="$TXPS" $(cat "$O/psx_elab.defs") $X -I. -I"$O" -Isys/de25 -Isys \
		$(cat "$O/psx_elab.f") > "$O/psx_elab.err" 2>&1; then
	echo "FAIL psx_elab ($O/psx_elab.err)"; grep '^%Error' "$O/psx_elab.err" | head -20 | sed 's/^/  /'; exit 1
fi
if grep -q '^%Warning-IMPLICIT' "$O/psx_elab.err"; then
	echo "FAIL psx_elab: an implicit net:"; grep '^%Warning-IMPLICIT' "$O/psx_elab.err" | sort -u | head | sed 's/^/  /'; exit 1
fi
# A net a port connection of PSX.sv reads above its declaration: Verilator resolves it, Quartus Prime Pro makes an
# implicit net there and drops the declaration's value (Warning 16746)
# shellcheck disable=SC2046,SC2086
verilator -E -P -DDE25_PIX_TX_PS="$TXPS" $(cat "$O/psx_elab.defs") $X -I. -I"$O" -Isys PSX.sv > "$O/psx_elab.pp"
python3 -I - "$O/psx_elab.pp" <<'PYEOF'
import re, sys
t = re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"', ' ', open(sys.argv[1]).read(), flags=re.S)
t = re.sub(r'struct\s*\{[^}]*\}', 'struct', t)
conn = []                                   # the text of every named port connection
for m in re.finditer(r'\.\w+\s*\(', t):
    d, j = 1, m.end()
    while d and j < len(t):
        d += {'(': 1, ')': -1}.get(t[j], 0); j += 1
    conn.append((m.end(), t[m.end():j - 1]))
first = {}
for pos, x in conn:
    for n in re.findall(r"(?<![\w.$'])[A-Za-z_]\w*", x): first.setdefault(n, pos)
bad = []
for m in re.finditer(r'^\s*(?:wire|reg|logic|integer)\b\s*(?:signed\b)?\s*(?:\[[^\]]*\]\s*)*([^;]*);', t, re.M):
    body = re.sub(r'\{[^{}]*\}|\([^()]*\)|\[[^\]]*\]', '', m.group(1))
    for part in body.split(','):
        n = re.match(r'\s*([A-Za-z_]\w*)', part)
        if n and first.get(n.group(1), m.start()) < m.start(): bad.append(n.group(1))
if bad:
    print('FAIL psx_elab: PSX.sv connects these to a port above their declaration: ' + ' '.join(sorted(set(bad)))); sys.exit(1)
PYEOF
echo "PASS psx_elab ($(wc -l < "$O/psx_elab.f") files)"
