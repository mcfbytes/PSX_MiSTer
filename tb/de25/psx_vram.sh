#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# The core's GPU (GHDL's netlist of rtl/gpu.vhd) and its DDR3 arbiter drawing into DDRAM2 (psx_vram_tb.sv), with the
# port built four ways: ref a plain memory at the DE10's latency, now ddr_axi4, ll ddr_ll, llap ddr_ll with
# MISTER_DE25_DDRAM2_AP. Every word read must be what the accepted writes left, no write longer than a beat, and
# where the draw order fixes the picture (clean=1) it must be ref's. The figures: de25/NOTES.md.
# usage: tb/de25/psx_vram.sh [CASE...]   (default: clean rst h480 r24 free; about 20 minutes)
# env:   DE25_TB_OUT (default tb/out/de25), PSX_VRAM_KEEP=1 (netlists and builds of the last run are used again).
# order [SEED...]: where the pictures of "free" differ from ideal memory, and why (below)
#        Needs GHDL with --synth and Verilator 5 on the host.
set -eu
cd "$(dirname "$0")/../.."
R=$PWD; O=${DE25_TB_OUT:-tb/out/de25}/psx_vram
for t in ghdl verilator; do command -v $t >/dev/null || { echo "tb/de25/psx_vram.sh: DID NOT RUN: no $t" >&2; exit 2; }; done
[ -n "${PSX_VRAM_KEEP:-}" ] || rm -rf "$O"; mkdir -p "$O"; O=$(cd "$O" && pwd)

# netlist NAME RTLDIR [wait]: NAME.v from a copy of RTLDIR; wait: a texture fetch and each row of a copy wait for an empty write queue
netlist() {
[ ! -s "$O/$1.v" ] || return 0
rm -rf "$O/src_$1" "$O/lib_$1"; S=$O/src_$1; L=$O/lib_$1; mkdir -p "$S" "$L"; cp -r "$2" "$S/rtl"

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
    ed('gpu_pixelpipeline.vhd', (r"\(state = REQUESTTEXTURE or ", r"((state = REQUESTTEXTURE and fifoOut_idle = '1') or "),
       (r"(kill the performance[^\n]*\n[^\n]*\n\s*if \(requestVRAMIdle = '1')\)", r"\1 and fifoOut_idle = '1')"))
    ed('gpu_vram2vram.vhd', (r"(state = READVRAM and requestVRAMIdle = '1')", r"\1 and fifoOut_idle = '1'"),
       (r"(xCnt\s*<= \(others => '0'\);\s*if \(requestVRAMIdle = '1')\)", r"\1 and fifoOut_idle = '1')"))
PYEOF
F="--std=08 -frelaxed -Wno-hide -Wno-library --workdir=$L"
# shellcheck disable=SC2086
(
	cd "$S/rtl"
	ghdl -a $F --work=mem "$R/de25/rtl/psx_ram_a5.vhd" SyncFifo.vhd SyncFifoFallThrough.vhd SyncFifoFallThroughMLAB.vhd
	ghdl -a $F "$R/de25/rtl/psx_ram_a5.vhd"
	for f in $(sed -n 's#.*\.\./rtl/\([A-Za-z_0-9]*\.vhd\) \] -library work.*#\1#p' "$R/de25/files_de25.qip" | sed '/^irq\.vhd$/,$d'); do
		ghdl -a $F -P"$L" "$f"
	done
	ghdl --synth $F -P"$L" --out=verilog gpu > "$S/gpu.v"
	mv "$S/gpu.v" "$O/$1.v"
) > "$O/$1.ghdl.log" 2>&1 || { echo "FAIL psx_vram: GHDL ($O/$1.ghdl.log)"; exit 1; }
}

build() {   # NAME NETLIST [verilator options]
	n=$1; v=$2; shift 2
	[ ! -x "$O/ob_$n/sim_$n" ] || return 0
	verilator --binary --timing -j 1 -O3 -CFLAGS -O1 --x-assign fast --x-initial fast -Wno-fatal -Wno-lint -Wno-style \
		-Wno-MULTIDRIVEN -Wno-BLKANDNBLK --top-module psx_vram_tb -DMISTER_LW -DMISTER_DE25 -DMISTER_DE25_DDRAM2_FB "$@" \
		--Mdir "$O/ob_$n" -o "sim_$n" tb/de25/psx_vram_tb.sv tb/de25/psx_vram_emif.sv "$O/$v.v" de25/rtl/psx_ram_a5.sv \
		sys/de25/de25_lp4b.sv sys/de25/ddr_axi4.sv sys/de25/ddr_ll.sv sys/de25/de25_axi_join.sv sys/de25/de25_rst_sync.sv \
		sys/de25/de25_ddram_split.sv sys/lw_cdc.sv > "$O/$n.err" 2>&1 || { echo "FAIL psx_vram: build $n ($O/$n.err)"; exit 1; }
}
netlist gpu rtl
build ref gpu -GIDEAL=1
build now gpu
build ll gpu -DMISTER_DE25_DDRAM2_LL
build llap gpu -DMISTER_DE25_DDRAM2_LL -DMISTER_DE25_DDRAM2_AP

# order: why the pictures of "free" differ. Upstream's own rtl and this one's on the plain memory and on the ports, and
# both again with the reads of "wait" above. PSX_UPSTREAM: a commit, or a directory with its rtl/. 64-bit words of VRAM that differ, of 131,072.
if [ "${1:-}" = order ]; then
	shift
	mkdir -p "$O/up"; U=${PSX_UPSTREAM:-a6da93c}
	if [ -d "$U/rtl" ]; then cp -r "$U/rtl" "$O/up/"; else git archive "$U" rtl | tar -x -C "$O/up"; fi
	netlist up "$O/up/rtl"; netlist wup "$O/up/rtl" wait; netlist wgpu rtl wait
	build up up -GIDEAL=1; build w_up wup -GIDEAL=1; build w_ll wgpu -DMISTER_DE25_DDRAM2_LL
	bad=0
	d() { [ -f "$O/$1.hex" ] && [ -f "$O/$2.hex" ] || { echo -; return; }; diff "$O/$1.hex" "$O/$2.hex" | grep -c '^<' || :; }
	for s in ${*:-1 2 3 4}; do
		rm -f "$O"/o_*
		while read -r n b a; do
			# shellcheck disable=SC2086
			"$O/ob_$b/sim_$b" +n=80 +scal=1 +seed="$s" $a +wlog="$O/o_$n.w" +dump="$O/o_$n.hex" > "$O/order.$s.$n.log" 2>&1 </dev/null || :
			grep -q '^DONE' "$O/order.$s.$n.log" && ! grep -q '^BAD\|^ERR\|^TIMEOUT' "$O/order.$s.$n.log" || { bad=1; echo "FAIL order $s $n"; }
			echo "seed $s $n: from ideal $(d o_ideal "o_$n") from held $(d o_wait-ideal "o_$n") $(grep '^early' "$O/order.$s.$n.log" | sed 's/.*for them:/early:/') $(grep '^DRAW' "$O/order.$s.$n.log")"
		done <<EOF
ideal up +lat=1
wait-ideal w_up +lat=1
de10 up +lat=10 +wps=16500
de10busy up +lat=10 +wps=16500 +jit=20
de25ideal ref +lat=1
now now
ll ll
llap llap
wait-de10 w_up +lat=10 +wps=16500
wait-ll w_ll
EOF
		for n in wait-de10 wait-ll; do cmp -s "$O/o_wait-ideal.hex" "$O/o_$n.hex" || { bad=1; echo "FAIL order $s $n is not wait-ideal's picture"; }; done
		cmp -s "$O/o_ideal.hex" "$O/o_de25ideal.hex" || { bad=1; echo "FAIL order $s this rtl is not upstream's on ideal memory"; }
	done
	[ $bad = 0 ] && echo "PASS tb/de25/psx_vram.sh order" || { echo "FAIL tb/de25/psx_vram.sh order"; exit 1; }
	exit 0
fi

bad=0
for c in ${*:-clean rst h480 r24 free}; do
	same=1
	case $c in
		clean) a="+n=80 +seed=1 +scal=1 +clean=1";;                 # one primitive at a time, none over the textures
		rst)   a="+n=10 +seed=11 +scal=1 +rst=60 +clean=1";;        # 60 core resets at random points, then the same
		h480)  a="+n=40 +seed=3 +h480=1 +scal=1"; same=0;;          # the 480p hack: two targets
		r24)   a="+n=40 +seed=4 +r24=1 +scal=1"; same=0;;           # the 24-bit mirror
		free)  a="+n=80 +seed=1 +scal=1"; same=0;;                  # as fast as it goes: the core's own races stay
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
