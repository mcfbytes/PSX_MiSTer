#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# After a synthesis: every RAM of the core's wrappers (de25/rtl/psx_ram_a5.sv) became a RAM block. Fails on an
# Info (276007) "RAM logic ... is uninferred" under emu (a RAM left in registers and LUTs), and prints how many of
# the wrappers' RAM nodes were inferred.
# usage: tb/de25/psx_ram_inferred.sh [SYN_RPT]   (default output_files/PSX_DE25.syn.rpt)
set -eu
cd "$(dirname "$0")/../.."
rpt=${1:-output_files/PSX_DE25.syn.rpt}
[ -s "$rpt" ] || { echo "psx_ram_inferred: no synthesis report $rpt"; exit 2; }
bad=$(grep -E 'Info \(276007\).*sys_top\|emu\|' "$rpt" || true)
n=$(grep -E 'Inferred (altsyncram|altdpram) megafunction .*sys_top\|emu\|.*psx_ram_a5\.sv' "$rpt" | grep -c . || true)
echo "psx_ram_inferred: $n wrapper RAM nodes inferred"
if [ -n "$bad" ]; then echo "$bad" | sed 's/^ */  /'; echo "FAIL psx_ram_inferred"; exit 1; fi
echo "PASS psx_ram_inferred"
