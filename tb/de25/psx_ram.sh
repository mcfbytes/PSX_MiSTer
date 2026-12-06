#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Benches de25/rtl/psx_ram_a5.sv against Intel's simulation models of the PSX core's Cyclone V RAMs (psx_ram_tb.sv)
# and checks the dispatch of de25/rtl/psx_ram_a5.vhd against every instance in rtl/ (psx_ram_sites.py).
# usage: tb/de25/psx_ram.sh ALTERA_MF_V
#   ALTERA_MF_V  Intel's altera_mf.v (Quartus's simulation library; not in this repository: Intel's licence)
# Runs iverilog on the host, or in the image DE25_TB_IMAGE (as tb/de25/de10_same.sh) when there is none.
set -eu
cd "$(dirname "$0")/../.."
mf=${1:?usage: tb/de25/psx_ram.sh ALTERA_MF_V}
python3 tb/de25/psx_ram_sites.py rtl | tail -1
out=$(mktemp -d "${TMPDIR:-/tmp}/psx_ram.XXXXXX"); trap 'rm -rf "$out"' EXIT
cp "$mf" "$out/altera_mf.v"
run() {
	if command -v iverilog >/dev/null 2>&1; then sh -c "$1"
	else docker run --rm -u "$(id -u):$(id -g)" -v "$PWD:/w:ro" -v "$out:$out" -w /w "${DE25_TB_IMAGE:?no iverilog: set DE25_TB_IMAGE}" sh -c "$1"; fi
}
run "iverilog -g2012 -o $out/tb.vvp -s psx_ram_tb tb/de25/psx_ram_tb.sv de25/rtl/psx_ram_a5.sv $out/altera_mf.v 2>&1 | grep -v 'coerced to inout\|sorry: constant selects' ; vvp -n $out/tb.vvp | tail -${PSX_RAM_TAIL:-12}" | tee "$out/log"
grep -q '^PASS ' "$out/log"
