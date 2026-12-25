#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Proves, for every input and any length of time, that the texture tags the DE25's pixel pipeline reads from an M20K
# (de25/rtl/gpu_pixelpipeline.vhd) are in every cycle what upstream's MLAB gives: the RAM's word at stage 0's address.
# The proof's RAM returns any value for a word that is written in the same cycle, as an M20K may.
# usage: tb/de25/psx_tagram.sh [faults]     faults: planted errors must fail
#        Needs GHDL with --synth and Yosys with yosys-smtbmc and z3 or yices on the host (a minute at most).
set -eu
cd "$(dirname "$0")/../.."
R=$PWD; O=${DE25_TB_OUT:-tb/out/de25}/psx_tagram; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); bad=0
for t in ghdl yosys yosys-smtbmc; do command -v $t >/dev/null || { echo "tb/de25/psx_tagram.sh: DID NOT RUN: no $t" >&2; exit 2; }; done
s=z3; command -v z3 >/dev/null || s=yices
prove() {   # [PATTERN REPLACEMENT]
	python3 -I - "$O" "$@" <<'PYEOF'
import re, sys
O = sys.argv[1]; t = open('de25/rtl/gpu_pixelpipeline.vhd', encoding='latin-1').read()
if len(sys.argv) > 2:
    t, n = re.subn(sys.argv[2], sys.argv[3], t); assert n == 1, 'the fault does not apply'
# the tag RAMs become ports
t, n = re.subn(r'(?s)      itagram : entity work\.dpram_dif.*?\n      \);\n', '      x_next(8*i+7 downto 8*i) <= std_logic_vector(tag_next(i)); tag_ram_q(i) <= x_ram(10*i+9 downto 10*i);\n'
    '      x_addr(8*i+7 downto 8*i) <= std_logic_vector(tag_addr(i)); x_q(10*i+9 downto 10*i) <= tag_q_b(i);\n', t); assert n == 1
t, n = re.subn(r'(?i)(entity gpu_pixelpipeline is\s*port\s*\()', r'''\1
 x_next, x_addr : out std_logic_vector(31 downto 0); x_q : out std_logic_vector(39 downto 0); x_ram : in std_logic_vector(39 downto 0);
 x_we : out std_logic; x_wa : out unsigned(7 downto 0); x_wd : out std_logic_vector(9 downto 0);''', t); assert n == 1
t = t.replace('   gfiltermemmult : for i', '   x_we <= tag_wren_a; x_wa <= tag_address_a; x_wd <= tag_data_a;\n   gfiltermemmult : for i', 1)
open(O + '/pp.vhd', 'w', encoding='latin-1').write(t)
PYEOF
	(
	cd "$O"; rm -rf lib; mkdir lib; F="--std=08 -frelaxed -Wno-hide -Wno-library --workdir=lib"
	# shellcheck disable=SC2086
	{ ghdl -a $F --work=mem "$R/de25/rtl/psx_ram_a5.vhd"; ghdl -a $F "$R/de25/rtl/psx_ram_a5.vhd"; ghdl -a $F -Plib "$R/rtl/pGPU.vhd"; ghdl -a $F -Plib pp.vhd
	ghdl --synth $F -Plib --out=verilog gpu_pixelpipeline > pp.v; }
	python3 -I - <<'PYEOF'
import re
v = open('pp.v').read(); m = re.search(r'module gpu_pixelpipeline\s*\((.*?)\);', v, re.S)
ports = re.findall(r'(input|output)\s+(?:reg |wire )?\s*(\[[^\]]*\])?\s*(\w+)', m[1]); assert len(ports) > 40, len(ports)
own = ('x_next', 'x_addr', 'x_q', 'x_ram', 'x_we', 'x_wa', 'x_wd', 'clk2x')
ins = [(r, n) for d, r, n in ports if d == 'input' and n not in own]
con = ', '.join('.%s(%s)' % (n, n) for _, n in ins) + ''.join(', .%s(%s)' % (n, n) for n in own)
open('p.sv', 'w').write('module p(input clk2x, input [39:0] any, ' + ', '.join('input %s %s' % x for x in ins) + ''');
wire [31:0] x_next, x_addr; wire [39:0] x_q; reg [39:0] x_ram; wire x_we; wire [7:0] x_wa; wire [9:0] x_wd;
reg [9:0] m [0:255];
gpu_pixelpipeline i(%s);
always @(posedge clk2x) if (x_we) m[x_wa] <= x_wd;
generate for (genvar j = 0; j < 4; j++) begin : g
	always @(posedge clk2x) x_ram[10*j +: 10] <= x_we && x_wa == x_next[8*j +: 8] ? any[10*j +: 10] : m[x_next[8*j +: 8]];
	reg ok = 0; always @(posedge clk2x) ok <= 1;   // from the first clock edge on
	always @* if (ok) assert (x_q[10*j +: 10] == m[x_addr[8*j +: 8]]);
end endgenerate
endmodule
''' % con)
PYEOF
	yosys -q -p "read_verilog -lib $R/de25/rtl/psx_ram_a5.sv" >/dev/null 2>&1 || :
	yosys -q -p "read_verilog -sv -lib $R/de25/rtl/psx_ram_a5.sv; read_verilog -sv -formal p.sv; read_verilog pp.v; hierarchy -top p; proc; flatten; opt_clean; delete */t:psx_a5_*; setundef -undriven -anyseq; memory_nordff; async2sync; opt -full; opt_clean -purge; dffunmap; opt_clean; write_smt2 -wires p.smt2; stat"
	) > "$O/build.log" 2>&1 || { echo "FAIL psx_tagram: build ($O/build.log)"; exit 1; }
	yosys-smtbmc -s $s -t 3 "$O/p.smt2" > "$O/base.log" 2>&1 && yosys-smtbmc -s $s -i -t 2 "$O/p.smt2" > "$O/step.log" 2>&1
}
if [ "${1:-}" = faults ]; then
	while IFS='|' read -r n a b; do
		if prove "$a" "$b"; then echo "FAIL fault $n not caught"; bad=1; else grep -qi "Assert failed\|FAILED" "$O"/*.log && echo "ok   fault $n caught" || { echo "FAIL fault $n: did not run"; bad=1; }; fi
	done <<'EOF'
no bypass|tag_past_d when \(tag_past_1\(i\) = '1'\)|tag_past_d when (false)
held in a stall|next_go = '0' or pipeline_stall = '1'\) else\s*stageS_u |next_go = '0') else stageS_u 
the clock enable|next_go   <= ce and not reset|next_go   <= not reset
the mode|next_go = '1' and pipeline_busy = '0'|next_go = '0'
EOF
else
	prove && echo "ok   the four tags read are the RAM's" || { bad=1; echo "FAIL $(cat "$O"/base.log "$O"/step.log 2>/dev/null | grep 'Assert\|Status' | tail -3)"; }
fi
[ $bad = 0 ] && echo "PASS tb/de25/psx_tagram.sh ${1:-}" || { echo "FAIL tb/de25/psx_tagram.sh ${1:-}"; exit 1; }
