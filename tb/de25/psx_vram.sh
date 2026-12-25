#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's GPU (GHDL's netlist of rtl/gpu.vhd) and its DDR3 arbiter drawing into DDRAM2 (psx_vram_tb.sv), with the
# port built four ways: ref a plain memory at the DE10's latency, now ddr_axi4, ll ddr_ll, llap ddr_ll with
# MISTER_DE25_DDRAM2_AP. Every word read must be what the accepted writes left, no write longer than a beat, and
# where the draw order fixes the picture (clean=1) it must be ref's. The figures: de25/NOTES.md.
# usage: tb/de25/psx_vram.sh [CASE...]   (default: clean rst h480 r24 free; about 20 minutes)
# env:   DE25_TB_OUT (default tb/out/de25), PSX_VRAM_KEEP=1 (netlists and builds of the last run are used again).
# or:    order|order24|feed|quads|quads24 [SEED...], time [KIND...], soak [SEED...], faults (below)
#        Needs GHDL with --synth and Verilator 5 on the host.
set -eu
cd "$(dirname "$0")/../.."
R=$PWD; O=${DE25_TB_OUT:-tb/out/de25}/psx_vram
for t in ghdl verilator; do command -v $t >/dev/null || { echo "tb/de25/psx_vram.sh: DID NOT RUN: no $t" >&2; exit 2; }; done
[ -n "${PSX_VRAM_KEEP:-}" ] || rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)

# netlist NAME RTLDIR [de25|wait|de25-FAULT]: NAME.v from a copy of RTLDIR; de25: with de25/rtl's files over it, FAULT
# planted; wait ("held"): every texture fetch, row of a copy and second triangle wait for an empty write queue
netlist() {
[ ! -s "$O/$1.v" ] || return 0
rm -rf "$O/src_$1" "$O/lib_$1"; S=$O/src_$1; L=$O/lib_$1; mkdir -p "$S" "$L"; cp -r "$2" "$S/rtl"
case ${3:-} in de25*) for z in divider gpu gpu_pixelpipeline gpu_poly gpu_vram2vram psx_vram_pending; do cp de25/rtl/$z.vhd "$S/rtl/"; done;; esac

# GHDL's synthesis cannot read these forms; the same values in others it can, in the copy only
python3 -I - "$S/rtl" "${3:-}" <<'PYEOF'
import glob, re, sys
R = sys.argv[1]
def ed(name, *subs):
    p = R + '/' + name; t = open(p, encoding='latin-1').read()
    for a, b in subs:
        t, n = re.subn(a, b, t)
        if not n: sys.exit('psx_vram: %s: no match for %s' % (name, a))
    open(p, 'w', encoding='latin-1').write(t)
for p in glob.glob(R + '/*.vhd'):
    t = open(p, encoding='latin-1').read()
    u = re.sub(r'(?ims)^[ \t]*--\s*synthesis\s+translate_off.*?^[ \t]*--\s*synthesis\s+translate_on[^\n]*', '', t)
    if u != t: open(p, 'w', encoding='latin-1').write(u)
rng = r'integer range 0 to \d+'
ed('gpu_crosshair.vhd', (r'(ypos_\w+\s*:\s*in\s+)' + rng, r'\1integer'))
ed('justifier_sensor.vhd', (r'(ypos_\w+\s*:\s*in\s+)' + rng, r'\1integer'))
ed('gpu_overlay.vhd', (r'(i_pixel_out_[xy]\s*:\s*in\s+)' + rng, r'\1integer'))
div = [(r'\b(div[1-6])(\s*): inout div_type;', r'\1\2: out div_type; \1i : in div_type;'),
       (r'\b(div[1-6])\.(done|quotient|remainder)', r'\1i.\2')]
ed('gpu_line.vhd', *div)
ed('gpu_poly.vhd', *div,
   (r'\babs\((vt\(\d\)\.[xy] - vt\(\d\)\.[xy])\)', r'to_integer(abs(to_signed(\1, 14)))'),
   (r'& x"00000000"\) \+ x"100000000" - 2048', r'& x"FFFFF800")'),
   (r'yBound     <= vt\(1-vo\)\.y;', 'if (vo = 0) then yBound <= vt(1).y; else yBound <= vt(0).y; end if;'),
   (r'yCoord     <= vt\(1 \+ vp\)\.y;', 'if (vp = 0) then yCoord <= vt(1).y; else yCoord <= vt(2).y; end if;'),
   (r'yBound     <= vt\(2 - vp\)\.y;', 'if (vp = 0) then yBound <= vt(2).y; else yBound <= vt(1).y; end if;'),
   (r'calc3      := \(to_signed\(vt\(1 \+ vp\)\.x, 13\) (.*?);',
    r'if (vp = 0) then calc3 := (to_signed(vt(1).x, 13) \1; else calc3 := (to_signed(vt(2).x, 13) \1; end if;'))
ed('gpu.vhd', (r'\b(div[1-6])(\s*)=> (line|poly)_div\((\d)\),', r'\1\2=> \3_div(\4), \1i => div_array(\4),'),
   (r'(?m)^\s*(line|poly)_div\(i\)\.(done|quotient|remainder)\s*<=[^\n]*\n', ''))
# upstream's text: GHDL drops the integer's sign here, Quartus 17 keeps it (commit 6fa3daa compared the netlists)
if 'to_integer(xStart(43 downto 32)) > drawingAreaRight' in open(R + '/gpu_poly.vhd', encoding='latin-1').read():
    ed('gpu_poly.vhd', (r'to_integer\(xStart\(43 downto 32\)\) > drawingAreaRight', 'xStart(43 downto 32) > signed("00" & drawingAreaRight)'))
if sys.argv[2] == 'wait':
    ed('gpu_pixelpipeline.vhd', (r"\(state = REQUESTTEXTURE or ", r"((state = REQUESTTEXTURE and fifoOut_idle = '1' and stage6_valid = '0') or "),
       (r"(kill the performance[^\n]*\n[^\n]*\n\s*if \(requestVRAMIdle = '1')\)", r"\1 and fifoOut_idle = '1' and stage6_valid = '0')"))
    ed('gpu_poly.vhd', (r'(vt\(2\) <= rec_vertices\(3\);)', r"\1 firstPixel <= '1';"))
    ed('gpu_vram2vram.vhd', (r"(state = READVRAM and requestVRAMIdle = '1')", r"\1 and fifoOut_idle = '1'"),
       (r"(xCnt\s*<= \(others => '0'\);\s*if \(requestVRAMIdle = '1')\)", r"\1 and fifoOut_idle = '1')"))
F = {   # planted faults: what they break must show
 'dy':    ('gpu_vram2vram.vhd', r'dstY - srcY = 1', 'dstY - srcY = 2'),
 'dx':    ('gpu_vram2vram.vhd', r'resize\(srcX - dstX, 11\) < widt', 'false'),
 'nogo':  ('gpu_vram2vram.vhd', r'(?m)^(\s*requestVRAM\w+\s*<=.*)row_go', r"\1requestVRAMIdle"),
 'queue': ('psx_vram_pending.vhd', r"live_l <= '1' when", "live_l <= '0' when"),
 'part':  ('psx_vram_pending.vhd', r"part = '1' and", "part = '1' and pix = '1' and"),
 'clash': ('psx_vram_pending.vhd', r"push_1 = '1' and", "push_1 = '1' and pix = '1' and"),
 'late':  ('gpu_pixelpipeline.vhd', r'texRead when \(state = REQUESTTEXTURE\)', 'texRead when (state = WAITTEXTURE)'),
 'line':  ('psx_vram_pending.vhd', r'(address_a\s*=> )push_ix\(16 downto 8\) & push_ix\(7\)', r"\1push_ix(15 downto 8) & push_ix(7) & '0'"),
 'stuck': ('psx_vram_pending.vhd', r'and not idle\)', "and '1')", r"if \(pop  = '1'\)", "if (pop = '1' and part = '0')"),
 'qrow':  ('gpu_poly.vhd', r'(address_a\s*=> std_logic_vector\(yPos)\(8 downto 0\)', r'\1(7 downto 0) & "0"'),
 'qfrom': ('gpu_poly.vhd', r'unsigned\(rowOld\(9 downto 0\)\) < unsigned', 'unsigned(rowOld(9 downto 0)) + 9 < unsigned'),
 'qlast': ('gpu_poly.vhd', r'<= unsigned\(rowOld\(20 downto 10\)\)', '< unsigned(rowOld(20 downto 13))'),
 'qgone': ('gpu_poly.vhd', r"rowClash = '1' and pipeline_busy = '0' and fifoOut_idle = '1'", "rowClash = '1' and pipeline_busy = '0'"),
 'qstuck':('gpu_poly.vhd', r"rowClash = '1' and pipeline_busy = '0' and fifoOut_idle = '1'", "rowClash = '1' and fifoOut_idle = '1' and fifoOut_idle = '0'"),
}
if sys.argv[2].startswith('de25-'):
    n, *s = F[sys.argv[2][5:]]; ed(n, *zip(s[::2], s[1::2]))
PYEOF
F="--std=08 -frelaxed -Wno-hide -Wno-library --workdir=$L"
# shellcheck disable=SC2086
(
	cd "$S/rtl"
	ghdl -a $F --work=mem "$R/de25/rtl/psx_ram_a5.vhd" SyncFifo.vhd SyncFifoFallThrough.vhd SyncFifoFallThroughMLAB.vhd
	ghdl -a $F "$R/de25/rtl/psx_ram_a5.vhd"
	for f in $(sed -n '/psx_ram_a5/d; s#.*rtl/\([A-Za-z_0-9]*\.vhd\) \] -library work.*#\1#p' "$R/de25/files_de25.qip" | sed '/^irq\.vhd$/,$d'); do
		[ -f "$f" ] || continue
		ghdl -a $F -P"$L" "$f"
	done
	ghdl --synth $F -P"$L" --out=verilog gpu > "$S/gpu.v"
	mv "$S/gpu.v" "$O/$1.v"
) > "$O/$1.ghdl.log" 2>&1 || { echo "FAIL psx_vram: GHDL ($O/$1.ghdl.log)"; exit 1; }
}

# the RAMs, with psx_vram_pending's and the texture tags' giving wrong data for an entry read while it is written, as an M20K may
sed 's/if (ren) q <= sdp_mem\[raddr\];/if (ren) q <= sdp_mem[raddr] ^ ((WAW == 10 \&\& WDW == 16 || WAW == 8 \&\& WDW == 10) \&\& wen \&\& we \&\& waddr == raddr ? 16'"'"'hA5A5 : 0);/' \
	de25/rtl/psx_ram_a5.sv > "$O/psx_ram_a5.sv"; grep -q A5A5 "$O/psx_ram_a5.sv"

build() {   # NAME NETLIST [verilator options]
	n=$1; v=$2; shift 2
	[ ! -x "$O/ob_$n/sim_$n" ] || return 0
	verilator --binary --timing -j 1 -O3 -CFLAGS -O1 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style \
		-Wno-MULTIDRIVEN -Wno-BLKANDNBLK --top-module psx_vram_tb -DMISTER_LW -DMISTER_DE25 -DMISTER_DE25_DDRAM2_FB "$@" \
		--Mdir "$O/ob_$n" -o "sim_$n" tb/de25/psx_vram_tb.sv tb/de25/psx_vram_emif.sv "$O/$v.v" "$O/psx_ram_a5.sv" \
		sys/de25/de25_lp4b.sv sys/de25/ddr_axi4.sv sys/de25/ddr_ll.sv sys/de25/de25_axi_join.sv sys/de25/de25_rst_sync.sv \
		sys/de25/de25_ddram_split.sv sys/lw_cdc.sv > "$O/$n.err" 2>&1 || { echo "FAIL psx_vram: build $n ($O/$n.err)"; exit 1; }
}
netlist gpu rtl de25
build ref gpu -DHOLD -GIDEAL=1
build now gpu -DHOLD
build ll gpu -DHOLD -DMISTER_DE25_DDRAM2_LL
build llap gpu -DHOLD -DMISTER_DE25_DDRAM2_LL -DMISTER_DE25_DDRAM2_AP

DE10="+lat=10 +wps=16500"   # the DE10 model
bad=0
ended() { grep -q '^DONE' "$1" && ! grep -q '^BAD\|^ERR\|^TIMEOUT' "$1"; }
d() { [ -f "$O/$1.hex" ] && [ -f "$O/$2.hex" ] || { echo -; return; }; diff "$O/$1.hex" "$O/$2.hex" | grep -c '^<' || :; }
fin() { [ $bad = 0 ] && echo "PASS tb/de25/psx_vram.sh $1" || { echo "FAIL tb/de25/psx_vram.sh $1"; exit 1; }; exit 0; }
others() {   # upstream's text (up), it with every read held (held), and this tree's rtl/ without de25/rtl's files (old_*)
	mkdir -p "$O/up"; U=${PSX_UPSTREAM:-a6da93c}
	if [ -d "$U/rtl" ]; then cp -r "$U/rtl" "$O/up/"; else git archive "$U" rtl | tar -x -C "$O/up"; fi
	netlist up "$O/up/rtl"; netlist held "$O/up/rtl" wait; netlist old rtl
	build up up -GIDEAL=1; build held held -GIDEAL=1; build old_ref old -GIDEAL=1; build old_now old
	build old_ll old -DMISTER_DE25_DDRAM2_LL; build old_llap old -DMISTER_DE25_DDRAM2_LL -DMISTER_DE25_DDRAM2_AP
}

# order, feed, quads (blended or masked, half of them folded), and with 24-bit rendering (24): the pictures on every
# memory, of upstream's text, of this one without its waits and with them. The last must
# be "held"'s everywhere. order draws "free"'s lists, feed commands that read what was just drawn, copied, filled or sent.
case ${1:-} in order|order24|feed|quads|quads24)
	m=$1; shift; others
	case $m in order) x="+n=80";; order24) x="+n=40 +r24=1";; feed) x="+n=150 +feed=1";; quads) x="+n=150 +quad=1";; *) x="+n=100 +quad=1 +r24=1";; esac
	for s in ${*:-1 2 3 4}; do
		rm -f "$O"/o_*
		while read -r n b a; do
			# shellcheck disable=SC2086
			"$O/ob_$b/sim_$b" $x +scal=1 +seed="$s" $a +dump="$O/o_$n.hex" > "$O/$m.$s.$n.log" 2>&1 </dev/null || :
			ended "$O/$m.$s.$n.log" || { bad=1; echo "FAIL $m $s $n: $(grep '^BAD\|^ERR\|^TIMEOUT' "$O/$m.$s.$n.log" | head -2)"; }
			echo "seed $s $n: from held $(d o_held "o_$n") from ideal $(d o_ideal "o_$n") $(grep '^early' "$O/$m.$s.$n.log" | sed 's/.*for them:/early:/') $(grep '^DRAW' "$O/$m.$s.$n.log") $(grep '^waits' "$O/$m.$s.$n.log" | sed 's/;.*//')"
			case $n in new*|held*) cmp -s "$O/o_held.hex" "$O/o_$n.hex" || { bad=1; echo "FAIL $m $s $n is not held's picture"; };; esac
			case $n in new*|held*) grep -q '^early.*texture 0 copy 0 other 0$' "$O/$m.$s.$n.log" || { bad=1; echo "FAIL $m $s $n read early"; };; esac
		done <<EOF
held held +lat=1
held-de10 held $DE10
ideal up +lat=1
de10 up $DE10
de10busy up $DE10 +jit=20
old-now old_now
old-ll old_ll
old-llap old_llap
new-ideal ref +lat=1
new-de10 ref $DE10
new-now now
new-ll ll
new-llap llap
EOF
	done
	fin $m;;
# time: forty commands of a kind, us, without the waits and with them. Kinds that read nothing just written must take the
# same time to the cycle.
time)
	others; shift; K=" $* "
	while read -r k ov name; do
		case "$K" in "  "|*" $k "*) ;; *) continue;; esac
		l="$name:"; de10=
		for v in "up $DE10" "old_ref $DE10" "ref $DE10" old_now now old_ll ll old_llap llap; do
			# shellcheck disable=SC2086
			set -- $v; b=$1; "$O/ob_$b/sim_$b" +n=40 +batch=$k +seed=1 ${2:-} ${3:-} +dump="$O/t.hex" > "$O/time.$k.$b.log" 2>&1 </dev/null || :
			ended "$O/time.$k.$b.log" || { bad=1; echo "FAIL time $k $b"; }
			u=$(sed -n 's/^DRAW \(.*\) us.*/\1/p' "$O/time.$k.$b.log"); l="$l $b $u"
			case $b in old*) was=$u;; up) ;; *) [ $ov = 1 ] || [ "$u" = "$was" ] || { bad=1; echo "FAIL time $name: $b $u, was $was"; };; esac
		done
		echo "$l"
	done <<EOF
1 0 polygon, flat
2 0 polygon, textured
4 0 polygon, textured and blended
3 0 rectangle, 15-bit texture
16 0 rectangle, 4-bit texture
5 0 line
6 0 fill
7 0 copy from elsewhere
8 0 copy one line up
9 0 copy sideways
10 0 copy two lines down
11 1 copy one line down, onto itself
12 1 copy one line down and right, wide
13 1 rectangle, then one textured from it
14 1 rectangle over its own texture
15 1 16x16 texture sent, then drawn from
17 0 quad, blended
18 1 quad, blended, folded
19 0 quad, blended, 8x8
20 1 quad, blended, 8x8, folded
EOF
	fin time;;
# soak: "feed" with resets aimed at the waits, with the clock enable dropped in them, and with the commands by DMA: the
# picture must be the undisturbed one's
soak)
	shift
	for s in ${*:-1 2}; do for q in "+feed=1" "+quad=1 +r24=1"; do for v in ref ll now; do
		l=; [ $v != ref ] || l=$DE10; case $v$q in ref+q*) l="+lat=40 +wps=60000";; esac   # slow: long waits to hit
		for a in "" "+rst=40 +rsth=1" "+cedrop=1" "+dma=1"; do
			# shellcheck disable=SC2086
			"$O/ob_$v/sim_$v" +n=100 $q +scal=1 +seed="$s" $l $a +dump="$O/s.hex" > "$O/soak.log" 2>&1 </dev/null || :
			[ -n "$a" ] || cp "$O/s.hex" "$O/s0.hex"
			r=ok; ended "$O/soak.log" && cmp -s "$O/s.hex" "$O/s0.hex" && grep -q '^early.*texture 0 copy 0 other 0$' "$O/soak.log" &&
				grep -q '^order: .* 0 wrong, 0 owed' "$O/soak.log" || { r=FAIL; bad=1; }
			echo "$r   seed $s ${q%%=*} $v ${a:-undisturbed}: $(d s0 s) words differ, $(grep '^early' "$O/soak.log" | sed 's/.*for them:/early:/') $(grep '^waits' "$O/soak.log") $(grep '^BAD\|^ERR\|^TIMEOUT' "$O/soak.log" | head -1)"
		done
	done; done; done
	fin soak;;
# faults: each planted fault of netlist's list must show in "feed"
faults)
	SF="+feed=1 +seed=1 $DE10"; SQ="+quad=1 +r24=1 +seed=6 +lat=40 +wps=60000"   # seed 6 has triangles that share few columns
	for q in feed quad; do
		s=$SF; [ $q = feed ] || s=$SQ
		# shellcheck disable=SC2086
		"$O/ob_ref/sim_ref" +n=150 $s +dump="$O/f0_$q.hex" > "$O/f0.log" 2>&1 || :
		ended "$O/f0.log" && grep -q '^early.*texture 0 copy 0 other 0$' "$O/f0.log" || { bad=1; echo "FAIL faults: $q without a fault"; }
	done
	for f in dy dx nogo queue part line clash late stuck qrow qfrom qlast qgone qstuck; do
		q=feed; s=$SF; case $f in q[!u]*) q=quad; s=$SQ;; esac
		netlist f_$f rtl de25-$f; build f_$f f_$f -DHOLD -GIDEAL=1
		# shellcheck disable=SC2086
		"$O/ob_f_$f/sim_f_$f" +n=150 $s +dump="$O/f.hex" > "$O/f_$f.log" 2>&1 || :
		w=; ended "$O/f_$f.log" || w="$w did not end;"
		grep -q '^early.*texture 0 copy 0 other 0$' "$O/f_$f.log" || w="$w $(grep '^early' "$O/f_$f.log" | sed 's/.*for them:/early:/');"
		cmp -s "$O/f0_$q.hex" "$O/f.hex" || w="$w $(d f0_$q f) words;"
		[ -n "$w" ] && echo "ok   fault $f caught:$w" || { bad=1; echo "FAIL fault $f not caught"; }
	done
	fin faults;;
esac

for c in ${*:-clean rst h480 r24 free}; do
	same=1
	case $c in
		clean) a="+n=80 +seed=1 +scal=1 +clean=1";;                 # one primitive at a time, none over the textures
		rst)   a="+n=10 +seed=11 +scal=1 +rst=60 +clean=1";;        # 60 core resets at random points, then the same
		h480)  a="+n=40 +seed=3 +h480=1 +scal=1"; same=0;;          # the 480p hack: two targets
		r24)   a="+n=40 +seed=4 +r24=1 +scal=1";;                   # the 24-bit mirror
		free)  a="+n=80 +seed=1 +scal=1";;                          # as fast as it goes
		*) echo "psx_vram: no case $c" >&2; exit 2;;
	esac
	for v in ref now ll llap; do
		# shellcheck disable=SC2086
		"$O/ob_$v/sim_$v" $a +dump="$O/$v.hex" > "$O/$c.$v.log" 2>&1 || :
		p=same; cmp -s "$O/ref.hex" "$O/$v.hex" || p=differs
		if grep -q '^DONE' "$O/$c.$v.log" && ! grep -q '^BAD\|^ERR\|^TIMEOUT' "$O/$c.$v.log" &&
				grep -q '^order: .* 0 wrong, 0 owed at the end; writes longer than a beat 0;' "$O/$c.$v.log" &&
				{ [ $same = 0 ] || [ $p = same ]; }; then r=ok; else r=FAIL; bad=1; fi
		echo "$r   $c $v picture $p; $(grep '^DRAW\|^order' "$O/$c.$v.log" | tr '\n' ' ')"
	done
done
[ $bad = 0 ] && echo "PASS tb/de25/psx_vram.sh" || { echo "FAIL tb/de25/psx_vram.sh"; exit 1; }
