#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Proves, for every input and any length of time, that the DE25's divider (de25/rtl/divider.vhd) is upstream's
# (rtl/divider.vhd) at the GPU's and the CPU's widths: done, busy and remainder in every cycle, and the quotient from the
# cycle before done until the next start (it is not used in between). By induction over the two dividers' registers.
# usage: tb/de25/psx_divider.sh [faults]     faults: three planted errors must fail
#        Needs GHDL with --synth and Yosys with yosys-smtbmc and yices or z3 on the host (seconds).
set -eu
cd "$(dirname "$0")/../.."
O=${DE25_TB_OUT:-tb/out/de25}/psx_divider; rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd); bad=0
for t in ghdl yosys yosys-smtbmc; do command -v $t >/dev/null || { echo "tb/de25/psx_divider.sh: DID NOT RUN: no $t" >&2; exit 2; }; done
s=z3; command -v z3 >/dev/null || s=yices
prove() {   # DIVIDEND_BITS DIVISOR_BITS [PATTERN REPLACEMENT]
	python3 -I - "$O" "$@" <<'PYEOF'
import re, sys
O, D, V = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
def src(p, name, regs, *sub):
    t = open(p).read()
    if sub:
        t, n = re.subn(sub[0], sub[1], t); assert n == 1, 'the fault does not apply'
    t = t.replace('entity divider is', 'entity %s is' % name).replace('of divider is', 'of %s is' % name)
    t = t.replace('remainder : out signed', 'remainder : out signed; ' + '; '.join('x_%s : out unsigned' % n for n, _ in regs))
    t = t.replace('done <= done_buffer;', 'done <= done_buffer;' + ''.join(' v_%s <= %s;' % (n, e[1:]) for n, e in regs if e[0] == '!'))
    t = t.replace('\nbegin \n', '\n' + ''.join('signal v_%s : %s;\n' % (n, 'std_logic' if n == 'rdy' else 'integer range %d downto 0' % D)
        for n, e in regs if e[0] == '!') + 'begin\n' + ''.join('x_%s <= %s;\n' % (n, e if e[0] != '!' else '(0 => v_rdy)' if n == 'rdy' else 'to_unsigned(v_%s, 6)' % n) for n, e in regs), 1)
    return t
common = [('qp', 'to_unsigned(QPointer, 6)'), ('rdy', '!Rdy_i'), ('akku', 'Akku'), ('dv', 'divisor_u'), ('sg', 'sign_dividend & sign_divisor')]
A = common + [('xp', '!XPointer'), ('du', 'dividend_u'), ('qu', 'quotient_u')]; B = common + [('sh', 'shifter'), ('lb', '(0 => lastbit)')]
w = dict(qp=6, rdy=1, akku=V + 1, dv=V + 1, sg=2, xp=6, du=D + 1, qu=D + 1, sh=D + 1, lb=1)
t = src('rtl/divider.vhd', 'da', A) + src('de25/rtl/divider.vhd', 'db', B, *sys.argv[4:6])
for e, regs in (('wa', A), ('wb', B)):
    P = ''.join('; x_%s : out unsigned(%d downto 0)' % (n, w[n] - 1) for n, _ in regs)
    t += '''library IEEE; use IEEE.std_logic_1164.all; use IEEE.numeric_std.all;
entity %s is port (clk, start : in std_logic; done, busy : out std_logic; dividend, dummy : in signed(%d downto 0); divisor : in signed(%d downto 0);
 quotient : out signed(%d downto 0); remainder : out signed(%d downto 0)%s); end entity;
architecture a of %s is begin i : entity work.%s port map (clk => clk, start => start, done => done, busy => busy, dividend => dividend, divisor => divisor,
 quotient => quotient, remainder => remainder%s); end architecture;
''' % (e, D - 1, V - 1, D - 1, V - 1, P, e, 'd' + e[1], ''.join(', x_%s => x_%s' % (n, n) for n, _ in regs))
open(O + '/d.vhd', 'w').write(t)
d = lambda p, regs: ''.join(' wire [%d:0] %s_%s;' % (w[n] - 1, p, n) for n, _ in regs)
c = lambda p, regs: ''.join(', .x_%s(%s_%s)' % (n, p, n) for n, _ in regs)
open(O + '/p.sv', 'w').write('''module p(input clk, input start, input [%(d)d:0] a, input [%(v)d:0] b);
wire ad, ab, bd, bb; wire [%(d)d:0] aq, bq; wire [%(v)d:0] ar, br;%(da)s%(db)s
wa i(.clk(clk), .start(start), .done(ad), .busy(ab), .dividend(a), .dummy(a), .divisor(b), .quotient(aq), .remainder(ar)%(ca)s);
wb j(.clk(clk), .start(start), .done(bd), .busy(bb), .dividend(a), .dummy(a), .divisor(b), .quotient(bq), .remainder(br)%(cb)s);
always @* begin
	assert (ad == bd && ab == bb && ar == br);
	if (a_rdy) assert (aq == bq);
	// the registers of the two
	assert (a_rdy == b_rdy && a_qp == b_qp && a_dv == b_dv && a_sg == b_sg && a_akku[%(V)d:1] == b_akku[%(V)d:1] && a_qp <= %(D)d);
	assert (b_lb == a_qu[0]);
	if (a_rdy) assert (b_sh == a_qu);
	else assert (a_akku[0] == b_akku[0] && a_xp == a_qp && b_sh == ((a_du << (%(D)d - a_qp)) | (a_qu >> (a_qp + 7'd1))));
end
endmodule
''' % dict(d=D - 1, v=V - 1, D=D, V=V, da=d('a', A), db=d('b', B), ca=c('a', A), cb=c('b', B)))
PYEOF
	( cd "$O"; rm -f ./*.cf
	ghdl -a --std=08 -frelaxed d.vhd && ghdl --synth --std=08 -frelaxed --out=verilog wa > a.v && ghdl --synth --std=08 -frelaxed --out=verilog wb > b.v
	yosys -q -p "read_verilog -sv -formal p.sv; read_verilog a.v b.v; prep -flatten -top p; async2sync; setundef -init -zero; opt -full; dffunmap; write_smt2 -wires p.smt2" ) > "$O/build.log" 2>&1 ||
		{ echo "FAIL psx_divider: build ($O/build.log)"; exit 1; }
	yosys-smtbmc -s $s -t 4 "$O/p.smt2" > "$O/base.log" 2>&1 && yosys-smtbmc -s $s -i -t 2 "$O/p.smt2" > "$O/step.log" 2>&1
}
if [ "${1:-}" = faults ]; then
	while IFS='|' read -r n a b; do
		if prove 33 33 "$a" "$b"; then echo "FAIL fault $n not caught"; bad=1; else grep -q "Assert failed\|FAILED" "$O"/*.log && echo "ok   fault $n caught" || { echo "FAIL fault $n: did not run"; bad=1; }; fi
	done <<'EOF'
the bit before done|- 2 downto 0\) & lastbit|- 2 downto 0) & '0'
the next digit|shifter\(dividend'length - 1\);|shifter(dividend'length);
the last bit kept too early|if \(QPointer = 0\) then lastbit|if (QPointer = 1) then lastbit
EOF
else
	prove 45 25 && echo "ok   45 / 25 bits (the GPU's six)" || { bad=1; echo "FAIL 45 / 25: $(grep 'Assert\|Status' "$O"/base.log "$O"/step.log | tail -3)"; }
	prove 33 33 && echo "ok   33 / 33 bits (the CPU's)" || { bad=1; echo "FAIL 33 / 33: $(grep 'Assert\|Status' "$O"/base.log "$O"/step.log | tail -3)"; }
fi
[ $bad = 0 ] && echo "PASS tb/de25/psx_divider.sh ${1:-}" || { echo "FAIL tb/de25/psx_divider.sh ${1:-}"; exit 1; }
