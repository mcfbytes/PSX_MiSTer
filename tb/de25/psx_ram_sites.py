#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# The guard on de25/rtl/psx_ram_a5.vhd's dispatch: that wrapper picks an Agilex 5 RAM form for each instance of the
# PSX core's dpram, dpram_dif and RamMLAB by its generics alone, so it is right only while every instance of a
# shape uses the ports the way its row below says. This reads every instance in rtl/*.vhd and fails (exit 1) on an
# instance whose shape has no row, or whose clocks, written ports or read ports differ from the row.
# usage: tb/de25/psx_ram_sites.py [RTL_DIR]   (default rtl)
import re, sys, glob, os

rtl = sys.argv[1] if len(sys.argv) > 1 else 'rtl'

# shape -> (form, clocks: 'same' | 'diff', ports that write, ports whose q is read)
DPRAM = {
	'default': ('tdp', 'same', None, None),
	(8, 32):   ('sdp_ab', 'diff', {'a'}, {'b'}),       # cpu icache: A writes on clk3x, B reads on clk1x
	(14, 32):  ('sdp_ba', 'diff', {'b'}, {'a'}),       # datacache tags: B writes on clk1x, A reads on clk2x
	(14, 6):   ('sdp_ba', 'diff', {'b'}, {'a'}),       # datacache addrsave
	(8, 8):    ('split', 'diff', {'a'}, {'a', 'b'}),   # cpu scratchpad: A reads+writes clk1x, B reads clk2x
}
DIF = {
	'default':       ('sdp_ab', None, {'a'}, {'b'}),
	(7, 64, 9, 16):  ('tdp_wn', 'same', {'a', 'b'}, {'a', 'b'}),  # memcard
	(7, 8, 4, 64):   ('x2', 'diff', {'a', 'b'}, {'a', 'b'}),       # joypad memory-card buffer
}

def strip(s):
	return re.sub(r'--[^\n]*', '', s)

def portmap(body):
	m = {}
	for k, v in re.findall(r'(\w+)\s*=>\s*((?:[^,()]|\((?:[^()]|\([^()]*\))*\))+)', body):
		m[k.lower()] = re.sub(r'\s+', ' ', v.strip())
	return m

def zero(v):
	return v is None or re.fullmatch(r"'0'", v) is not None

def open_(v):
	return v is None or v.lower() == 'open'

# Generics that are the instantiating entity's own constants, resolved from its one instance (checked below).
RESOLVE = {'datacache.vhd': {'SIZEBITS': 14, 'BITWIDTH': 32, 'ADDRSAVEBITS + 1': 6}}

bad = 0; n = 0
cpu = strip(open(os.path.join(rtl, 'cpu.vhd'), encoding='latin-1').read())
dc = re.findall(r'entity\s+work\.datacache\s*generic\s+map\s*\((.*?)\)', cpu, re.S | re.I)
if len(dc) != 1 or portmap(dc[0]) != {'size': '16384', 'sizebasebits': '19', 'bitwidth': '32'}:
	print(f'BAD cpu.vhd: datacache instances {dc}: RESOLVE assumes one, SIZE 16384, SIZEBASEBITS 19, BITWIDTH 32'); bad += 1
files = {os.path.basename(f): f for f in glob.glob(os.path.join(rtl, '*.vhd'))}
if rtl == 'rtl':   # the DE25's copies in place of rtl's files, and its own
	files.update({os.path.basename(f): f for f in glob.glob('de25/rtl/*.vhd') if 'psx_ram_a5' not in f})
for _, f in sorted(files.items()):
	src = strip(open(f, encoding='latin-1').read())
	for m in re.finditer(r'entity\s+(?:\w+\.)?(dpram_dif|dpram|RamMLAB)\b\s*(generic\s+map\s*\((.*?)\))?\s*port\s+map\s*\((.*?)\)\s*;',
	                     src, re.S | re.I):
		ent = m.group(1).lower(); g = portmap(m.group(3) or ''); p = portmap(m.group(4)); n += 1
		line = src[:m.start()].count('\n') + 1
		where = f'{os.path.basename(f)}:{line}'
		if ent == 'rammlab':
			print(f'{where}: RamMLAB {g.get("width")}x{g.get("widthad")} -> mlab'); continue
		res = RESOLVE.get(os.path.basename(f), {})
		def num(k):
			v = g.get(k)
			try: return int(v)
			except (TypeError, ValueError): return res.get(v, v)
		if ent == 'dpram':
			shape = (num('addr_width'), num('data_width')); table = DPRAM
		else:
			shape = (num('addr_width_a'), num('data_width_a'), num('addr_width_b'), num('data_width_b')); table = DIF
		row = table.get(shape, table['default'])
		form, clocks, wr, rd = row
		ca, cb = p.get('clock_a'), p.get('clock_b')
		w = {x for x in 'ab' if not zero(p.get(f'wren_{x}'))}
		r = {x for x in 'ab' if not open_(p.get(f'q_{x}'))}
		errs = []
		same = (ca == cb)
		if clocks == 'same' and not same: errs.append(f'clocks {ca}/{cb} differ')
		if clocks == 'diff' and same: errs.append(f'one clock {ca}, row expects two')
		if form == 'tdp' and not same: errs.append(f'default single-clock form, clocks {ca}/{cb}')
		if wr is not None and not w <= wr: errs.append(f'writes {sorted(w)}, row allows {sorted(wr)}')
		if rd is not None and not r <= rd: errs.append(f'reads {sorted(r)}, row allows {sorted(rd)}')
		if form == 'sdp_ab' and (p.get('clken_a') or ('cs_a' in p) or ('cs_b' in p)):
			errs.append('clken_a/cs on an SDP site (the form keeps clken_b only)')
		if form == 'sdp_ba' and (p.get('clken_b') or p.get('clken_a')):
			errs.append('clken on a reversed SDP site')
		if form in ('tdp_wn', 'x2', 'split') and (('cs_a' in p) or ('cs_b' in p)):
			errs.append('cs on a form without cs')
		# Quartus Prime Pro leaves a true dual-port with a live clock enable in logic (Info 276007, "asynchronous read
		# logic"): the single-clock and lane forms need their enables absent or '1'
		if form in ('tdp', 'tdp_wn') and any(p.get(k) not in (None, "'1'") for k in ('clken_a', 'clken_b')):
			errs.append('a clock enable on a true dual-port form (it would be built in logic)')
		if form == 'x2' and (p.get('clken_a') or p.get('clken_b')):
			errs.append('clken on the x2 form')
		if form == 'split' and p.get('clken_b'):
			errs.append('clken_b on the split form')
		tag = 'BAD ' if errs else ''
		if errs: bad += 1
		print(f'{tag}{where}: {ent}{shape} {ca}/{cb} writes {"".join(sorted(w)) or "-"} reads {"".join(sorted(r)) or "-"} -> {form}'
		      + (f'  [{"; ".join(errs)}]' if errs else ''))
print(f'{n} instances, {bad} BAD')
sys.exit(1 if bad or n == 0 else 0)
