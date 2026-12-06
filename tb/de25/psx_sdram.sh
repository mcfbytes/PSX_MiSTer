#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# rtl/sdram.sv read without MISTER_DE25 (the DE10's controller) and with it, on one random traffic of CPU reads,
# cache lines, writes, DMA runs, downloads and forced refreshes (psx_sdram_tb.sv): every SDRAM pin and every
# output must be the same in every cycle. Then the same with MISTER_DE25_SDRAM_CL3, which must differ.
# usage: tb/de25/psx_sdram.sh [REQUESTS]   (default 300000, about 4 minutes)
# env:   DE25_TB_OUT (default tb/out/de25); DE25_TB_IMAGE, an image with Icarus Verilog when the host has none
set -eu
cd "$(dirname "$0")/../.."
N=${1:-300000}
O=${DE25_TB_OUT:-tb/out/de25}/psx_sdram
if [ -z "${DE25_TB_INNER:-}" ] && ! command -v iverilog >/dev/null 2>&1; then
	[ -n "${DE25_TB_IMAGE:-}" ] || { echo "tb/de25/psx_sdram.sh: needs Icarus Verilog, or DE25_TB_IMAGE" >&2; exit 2; }
	mkdir -p "$O"; OA=$(cd "${DE25_TB_OUT:-tb/out/de25}" && pwd)
	case $OA in "$PWD"|"$PWD"/*) V="";; *) V="-v $OA:$OA";; esac
	exec docker run --rm -u "$(id -u):$(id -g)" -e DE25_TB_INNER=1 -e DE25_TB_OUT="${DE25_TB_OUT:-tb/out/de25}" \
		$V -v "$PWD:/w" -w /w "$DE25_TB_IMAGE" sh tb/de25/psx_sdram.sh "$N"
fi
mkdir -p "$O"

# side NAME MODULE [defines]: rtl/sdram.sv as that build reads it, under the module name MODULE. Icarus has no
# "inout reg": the DE10 text's SDRAM_DQ register becomes dq_r driving the wire, in this copy only.
side() {
	n=$1 m=$2; shift 2
	iverilog -E "$@" -o "$O/$n.pp" rtl/sdram.sv
	if grep -q 'inout  reg \[15:0\]  SDRAM_DQ' "$O/$n.pp"; then
		sed -e "s/^module sdram\$/module $m/" -e 's/inout  reg \[15:0\]  SDRAM_DQ,/inout [15:0] SDRAM_DQ,/' \
			-e 's/SDRAM_DQ *<=/dq_r <=/' \
			-e 's/^reg \[13:0\] refresh_count = /reg [15:0] dq_r; assign SDRAM_DQ = dq_r;\nreg [13:0] refresh_count = /' \
			"$O/$n.pp" > "$O/$n.sv"
		[ "$(grep -c 'dq_r <=' "$O/$n.sv")" -gt 0 ] && grep -q 'assign SDRAM_DQ = dq_r' "$O/$n.sv" ||
			{ echo "FAIL psx_sdram: the DE10 text's SDRAM_DQ register was not found as expected"; exit 1; }
	else sed -e "s/^module sdram\$/module $m/" "$O/$n.pp" > "$O/$n.sv"; fi
	grep -q "^module $m\$" "$O/$n.sv" || { echo "FAIL psx_sdram: no module sdram in rtl/sdram.sv"; exit 1; }
}
# run NAME B-FILE REQUESTS STRICT
run() {
	iverilog -g2012 -Ppsx_sdram_tb.N="$3" -Ppsx_sdram_tb.STRICT="$4" -s psx_sdram_tb -o "$O/$1.vvp" \
		tb/de25/psx_sdram_tb.sv tb/de25/psx_sdram_model.sv "$O/de10.sv" "$2"
	vvp -n "$O/$1.vvp" > "$O/$1.log" 2>&1 < /dev/null || true
}

side de10 sdram_a
side de25 sdram_b -DMISTER_DE25
side cl3  sdram_b -DMISTER_DE25 -DMISTER_DE25_SDRAM_CL3

run same "$O/de25.sv" "$N" 1
grep '^requests\|^read32\|^cache\|^write' "$O/same.log" || true
if grep -q '^PASS$' "$O/same.log" && ! grep -q '^FAIL\|DIFF\|^TIMEOUT' "$O/same.log"; then
	echo "ok   the DE25 build against the DE10's: $N requests, every cycle the same"
else
	grep -m3 'DIFF\|^TIMEOUT' "$O/same.log" || true
	echo "FAIL psx_sdram ($O/same.log)"; exit 1
fi

# the bench must see a controller that is one cycle later
run cl3 "$O/cl3.sv" 2000 0
if grep -q '^FAIL$' "$O/cl3.log" && grep -q 'DIFF' "$O/cl3.log"; then
	echo "ok   MISTER_DE25_SDRAM_CL3 differs: $(grep -m1 '^requests' "$O/cl3.log")"
else
	echo "FAIL psx_sdram: the CL3 build does not differ from the DE10's ($O/cl3.log)"; exit 1
fi
echo "PASS tb/de25/psx_sdram.sh"
