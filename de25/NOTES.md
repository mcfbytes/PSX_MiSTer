# Notes: the PSX core on the DE25-Nano

Why things are as they are in this branch, what is estimated, and what to try on a board. The build and its board runs
are in the README's section "DE25-Nano". Nothing here has been built or run on a board since the merge of 63e2dd6.

## Upstream 63e2dd6 merged (3 fixes since a6da93c)

All in `rtl/cd_top.vhd` and `rtl/mdec.vhd`, which the DE25 builds from `rtl/` (no copy in `de25/rtl` to follow). No
Verilog, RAM, port or SDC change; no integer that can be negative goes to a `natural`; divisions are by powers of two.

| Commit | What it does | Try |
|---|---|---|
| b6d8f86 | CD seek times as measured on a console | A disc game that streams and seeks: loading, FMV and CD music in step |
| 1945e8c | The MDEC's delay per block in 15-bit mode, 2171 to 1532 clocks | 15-bit FMVs: speed and sound in step |
| 231195f | The MDEC stays busy until its output is read | The same FMVs to their end |

## Upstream a6da93c merged (17 fixes since cd17b5a)

All 17 are in `rtl/*.vhd`. Upstream did not touch `sys/`, `PSX.sv`, the SDC or the project files, so nothing was
left out. Read for this board:

- No Verilog changed, so no net is used before its declaration, and no new Cyclone V primitive came in. The four MDEC
  RAMs that grew by a bit (6 address bits; 11 to 12 and 30 to 31 data bits) keep the RAM form they had
  (`tb/de25/psx_ram.sh`), and the run-length FIFO is now 22 bits wide.
- No `std_logic` generic, and no integer that can be negative goes to a `natural` operand. The MDEC scales a magnitude
  (`calcmag`, 0 and up) and puts the sign back with integer arithmetic. No line needed a change under `MISTER_DE25`.
- Longest new paths, from reading: the MDEC's scaling (absolute value, two products, rounding, clamp) in one `clk_1x`
  cycle of 29.5 ns, and its colour sum, rounding and clamp in one `clk_2x` cycle of 14.8 ns. The build of 2026-12-15 had
  5.5 and 4.3 ns to spare on these clocks. Look at `imdec` first in the timing report.
- The DMA and CPU changes count SDRAM cycles, which are the DE10's on this board (`tb/de25/psx_sdram.sh`). The GPU
  changes make DMA wait for the drawing engine, so the speed of the video RAM shows more than before: see below.

The DE25 rewrites of five VHDL files (`cd_top`, `gpu_poly`, `joypad`, `joypad_pad`, `psx_top`: same values, no negative
`natural`) are not under a macro, as VHDL has none; they were there before the merge and merged without a conflict.

### What each fix does, and what to run on the board

The games are the ones upstream's commits name. "DE10" in a row means: compare with a DE10-Nano on upstream's build.

| Commit | What it does | Try |
|---|---|---|
| 68edaeb | GP1(10h) index 7 answers GPU version 2 | Warpgate (homebrew): clean graphics |
| 3c7c350 | GP0(1Fh) interrupt requests are no longer lost; interlaced drawing uses the field GPUSTAT bit 31 shows | Half-Life (homebrew): no slowdown. Motor Toon Grand Prix, options: no lines at the lower right |
| 46d5d2c | One CPU bus access between linked-list entries, as the console allows | The Granstream Saga (USA): back to the title. Tsuridou Keiryuu Mizuumi-hen (Japan) |
| d4a71f2 | A short seek waits for the disc to turn; GetlocP's 2-second offset gone | Parasite Eve 2, Ballerburg, Transformers; PSXFunkin (homebrew): music in time |
| 88e2570 | A GTE register write cancelled by an interrupt is not done twice | Gran Turismo: a whole replay and the disc's demos stay on the road |
| f514699 | The odd-line bit moves when the display starts at line 0 | Net Yaroze 2014, NTSC: a picture after loading |
| d861987 | GPUSTAT bit 26 is ready only with an empty command queue | 240p Test Suite: a steady main menu |
| 031bf3d | A blend's background read wraps at X = 1024 | Persona: fog without flicker |
| ac69cb4 | Lines below the display's end are black, not the next buffer | Formula 1 Championship Edition: no stripe at the bottom |
| 9f1a35c | The display fetch wraps at X = 1023 on its own line | Strikers 1945: the FMV's right side is steady |
| 1e6494c | MDEC arithmetic exact to the bit | Nuclear Strike: no dots on the terrain. Two other games' FMVs, 15 and 24 bit |
| f35b4b3 | A block upload to the GPU does not wait for the CPU's write queue | SpongeBob SuperSponge: right textures |
| 3e2b728 | DMA stops after an incomplete line command | Doraemon 2: flames and sprites there |
| da3208d | Track numbers 80 to 99 are found | A disc with more than 79 tracks, last tracks |
| 08633cc | GP1(00h) selects NTSC | The Next Tetris (PAL): no hang at 480i |
| 085448e | Polygon DMA requests drop at the console's time | Driver: a steady menu |
| b7a13a8 | GP0 DMA requests and list timing | Chrono Cross: no flicker |

And on this board in particular:

- **480i to 480p Hack** on a 3D 480i title, on and off while it runs, with "Fixed VBlank", the vertical crop and "Render
  24 Bit" each set first: they must have no effect beside it, as on the DE10. Leave the game by a reset in this mode too.
- Everything the README lists as run on older builds: Castlevania: Symphony of the Night from the BIOS, FMV, a savestate
  saved and loaded, a memory card saved, a PAL disc and back to an NTSC disc.
- Reset the core, load another disc and load a savestate during heavy drawing, 20 times each: the picture must come back.
- The frame-rate overlay against a DE10 in one heavy scene of Gran Turismo, Driver and Chrono Cross.

## The video RAM's port

**Who uses `DDRAM2`, and how** (read in the RTL; `tb/de25/psx_vram.sh` runs the real GPU,
and a copy of the arbiter with a stand-in for the memory cards and SPU):

| User | Longest read | Longest write | Takes data |
|---|---|---|---|
| GPU: textures, palettes, blending, copies, display (`gpu.vhd`) | 128 words | 1 word | on DOUT_READY alone |
| Memory cards and SPU, through the arbiter in `psx_top.vhd` | 128 (cards, on 1 KiB blocks), 16 (card buffer), 8 (SPU) | 1 | on DOUT_READY alone |
| Savestates and rewind (`savestates.vhd`) | 1 | 1 | on DOUT_READY alone |
| The scaler (debug framebuffer, 480p hack, 24-bit render) | its own port | none | `ddr_axi4`, with or without `_LL` |

- A 128-word read takes 32 or 33 lines. A video RAM line is 2 KiB, and since 031bf3d and 9f1a35c the display's, the
  textures' and the drawing's reads stop at its end. Only a copy that runs past X = 1023 still reads across it, and so
  can cross a 4 KiB page.
- `ddr_ll` keeps BUSY high while it hands over the first words of such a read. No user here looks at BUSY while it takes
  data: BUSY only holds back the next command. So this core does not depend on that being changed.
- **Resets.** Every write is one word, so a core reset cannot cut a burst. The GPU holds RD and WE through a reset until
  BUSY falls. The arbiter does drop a command that still waits, which the port has not taken and does not remember.
  Words of a read under way still come. The savestate unit, which every core reset starts, waits at least 2,048
  `clk_2x` cycles (30 us) before it uses the memory, and the longest read takes about 3 us.
- **Open:** the framework's own `ddr_ll` bench, with AWREADY held low for a long time, read wrong data, and whether the
  bench or the port is wrong is not known yet. Every user above reads back what was written through this port, so all of
  them depend on the answer. This core's bench does not hold AWREADY low for long, so it says nothing about that case.

**Drawing time.** The bench draws random command lists with the real GPU, on the framework's timing model of the LPDDR4
controller. "DE10" is a plain memory with 9 clocks to the first word, an estimate and not the DE10's memory.

| Case | DE10 | `ddr_axi4` | `ddr_ll` | `ddr_ll`, `_AP` |
|---|---|---|---|---|
| One primitive at a time | 6.87 ms | 11.13 | 10.19 | 10.21 |
| As fast as it goes | 8.94 | 15.77 | 14.14 | 14.13 |
| 480i to 480p hack | 2.37 | 5.82 | 5.11 | 5.13 |
| Render 24 Bit | 3.56 | 8.91 | 7.79 | 7.77 |

- `ddr_ll` saves 8 to 13 % of the drawing time and stays slower than the DE10, so it takes nothing from accuracy.
  `_AP` changes less than 0.4 % either way.
- The 480p hack and "Render 24 Bit" write every word twice, to addresses 4 MiB apart. In the model both are in one bank,
  so each write closes the other's row, and drawing takes more than twice the DE10's time. The real controller may place
  them otherwise: look at the frame rate with the hack on.
- Every word read was right in every case. Where the draw order fixes the picture, it is the plain memory's to the bit.
  Drawn as fast as it goes it differed from it on every port, and on the DE10 too: see the next section.

### Reads that wait: pictures that no longer depend on the memory's speed

`tb/de25/psx_vram.sh order` draws the same lists with upstream's `rtl/` (a6da93c), with this one's (what the DE10
gets) and with the DE25's files. The DE10's memory is a model: 10 `clk_2x` cycles (148 ns) to the first word and 16.5
ns a write, from the DE10-Nano row of `docs/DE25-DDR-LATENCY.md`. "Busy" adds 0 to 20 cycles to each read, which is a
guess. "Held" is a test copy in which each row of a copy, each texture fetch and each second triangle of a quad waits
for an empty write queue. 16 seeds of 80 commands, 64-bit words of 131,072 that differ from "held", and words read too
early:

| Text and memory | Words from "held" | Early words, copy / texture |
|---|---|---|
| Upstream's: ideal (1 cycle) / DE10 model / busy | 383 / 372 / 347 | 900 / 4, 971 / 7, 1133 / 7 |
| Without the waits: `ddr_axi4` / `ddr_ll` / `ddr_ll` with `_AP` | 525 / 445 / 496 | 1313 / 8, 1227 / 6, 1351 / 5 |
| **DE25: all five memories** | **0** | **0 / 0** |

`feed`, six seeds of commands that read what was just drawn, copied, filled or sent, gives 0 as well. So do blended and
masked quads, half of them folded over themselves (`quads`), and the 24-bit mode, whose picture includes its second
copy of the video RAM (`order24`, `quads24`):

| Text and memory | `order24`, 16 seeds | `quads`, 6 seeds | `quads24`, 6 seeds |
|---|---|---|---|
| Upstream's on the DE10 model | 361 | 17 | 493 |
| Without the waits: `ddr_axi4` / `ddr_ll` / with `_AP` | 1378 / 1036 / 985 | 56 / 44 / 46 | 5055 / 3339 / 3295 |
| **DE25: all five memories** | **0** | **0** | **0** |

- **The cause.** GP0(80h), a copy inside video RAM, waits for an empty write queue before its first row only. The read
  of a later row can overtake the last pixels of the row before. A texture fetch does not wait at all. Slower memory
  leaves more pixels in the queue, so this board had more wrong words than a DE10.
- **The copy** (`de25/rtl/gpu_vram2vram.vhd`). Only a target one line below the source, with columns that meet, reads
  the row just written. Then, and only then, each row waits for an empty queue.
- **Textures** (`de25/rtl/gpu_pixelpipeline.vhd`, `psx_vram_pending.vhd`). A fetch waits while the queue may hold its
  word. Two small RAMs keep the number of the last word queued for each column of a band and for each line. The answer
  is never a false no. It is looked up while the cache decides on a miss, so a fetch without overlap loses no clock.
- **Blended or masked quads** (`de25/rtl/gpu_poly.vhd`). They read the picture behind them row by row, and upstream
  waits before the first triangle only. The second could read where the first was not written yet. One M20K keeps the
  first and last x of each row of the first triangle. A row of the second that shares a pixel with it waits until the
  queue has been empty once. After that nothing of the first is left, so a quad waits at most once.
- **The DE10** keeps `rtl/` as it was. `tb/de25/psx_vhd_same.py` proves that the DE25's copies are `rtl/`'s files
  outside their marked blocks. After an upstream merge that changes one of the copied files, the copy must follow; the
  check says so.

**Why "held" is right.** For copies there is a measurement. The picture that comes with the public test
`gpu/vram-to-vram-overlap` (ps1-tests) fits "read a row, write it, read the next" in all 147 of its cases, with no
wrong pixel; reading the source first misses up to 240 pixels where the target is one line down. DuckStation's source
says that it was checked on a console. Upstream's c68456b, which waits before the first row, has the same aim. For
textures there is none. Real hardware has a 2 KB texture cache and may return old texels from it. The core's own cache
does that too, and it still does: only a fetch that misses the cache waits. So the wait makes the order of memory
right and says nothing about the cached case. Nothing found speaks against it. Upstream's comment calls the behaviour
of real hardware unclear and leaves the wait out for speed. To drop it, tie `texHold` to '0' in `de25/rtl/gpu.vhd`.

**Drawing time** (`psx_vram.sh time`, microseconds for a batch, `ddr_ll`; the DE10 model has upstream's text):

| Command | DE10 model | Before | With the waits |
|---|---|---|---|
| Polygon: flat / textured / blended | 767 / 7287 / 8480 | 767 / 11692 / 13627 | the same |
| Rectangle, 15-bit / 4-bit texture | 7030 / 1440 | 11292 / 1500 | the same |
| Line / fill | 76 / 528 | 77 / 523 | the same |
| Copy from elsewhere / up / sideways / two down | 2305 / 2276 / 2276 / 2276 | 2772 / 2696 / 2844 / 2838 | the same |
| Copy one line down, onto itself | 2276 | 2898 | 2957 (+2.0 %) |
| Copy one line down and right, wide | 6283 | 6951 | 6960 (+0.1 %) |
| Texture just drawn / over itself / just sent | 8698 / 7350 / 996 | 13282 / 11736 / 1512 | the same |
| Quad, blended: large / 8x8 | 2651 / 289 | 3534 / 410 | the same |
| Quad, blended, folded: large / 8x8 | 2413 / 282 | 3260 / 384 | 3260 / 386 (+0.5 %) |

With `ddr_axi4` the folded quads take 0 % and 1.0 % longer. The two copies take 5.4 % and 1.6 % longer, the rest the
same or less. The lists of `order` take 0.01
% longer on `ddr_ll`, those of `feed`, which are all overlap, 1.7 %. The overlapping copies are slower than on the
DE10 model, by 30 % and 11 %; they were before the waits too (27 % and 11 %), as all reads are on this board.

**No deadlock.** A wait stops new pixels, not the queue: the arbiter goes on writing while a read is held, and an
empty queue ends every wait. `soak` ran two seeds of `feed` and two of quads on three memories with 14 to 31 of 40
resets in a wait (half with a savestate's reset), with the clock enable dropped in 70 to 938 waits, and with the
commands sent by DMA. All ended with the right picture. A savestate or pause cannot begin in a wait, as `SS_Idle`
needs an idle drawing unit and an empty queue. The quad runs drop the clock enable only while the pipeline is empty.
With pixels in it upstream's own text loses some, as its texture and palette RAMs go on reading; a real pause never
comes there. A whole save and load was not run. `faults` plants 14 faults, and each is caught.

**On the board:** the test above from ps1-tests, against its picture.

**Switched on:** `MISTER_DE25_DDRAM2_LL` and `MISTER_DE25_DDRAM2_AP`, in a commit of their own, so that they can go if the
fit has no room. On the board, look for wrong textures, flicker and sound faults that a build without them does not have,
and load the core again from the menu 20 times.

**Framework request.** `ddr_ll` merges writes into one open line. With two, the hack's and the 24-bit mode's write pairs
would merge as well.

## Room on the device

The build of 2026-12-15 needed 46,136 of 46,800 ALMs and 4,679 of 4,680 LABs. None of this is from a fit:

- **The upstream merge: about nothing.** Yosys counts of the six changed parts, before and after: MDEC 1,098 to 950,
  DMA 2,204 to 2,292, memory mux 1,201 to 1,204, GPU 9,438 to 9,551, CD 4,504 to 4,536, CPU 3,705 to 3,627. That is 10
  more of 22,150. Yosys counts more than Quartus does here, and a difference this small is within its noise.
- **`ddr_ll` with `_AP`: about 850 to 950 more.** `ddr_ll` took 1,393 in the N64 core's fit, the `ddr_axi4` port it
  replaces 601 in this core's, and the join with the scaler's port is guessed at 50 to 150. The sum is about 47,000,
  over the device in the normal mode. (The framework of 206dc07 has not been counted here.)
- **The reads that wait: about 255 more, and 3 M20K.** Yosys counts 9,551 for the GPU before, 9,726 with the copy and
  the textures and 9,807 with the quads.
- **Taken back: about 535**, below. The sum is then about 46,750 of 46,800. That is no comfortable fit, hence
  the next line.
- **`OPTIMIZATION_MODE "AGGRESSIVE AREA"` is on** in `PSX_DE25.qsf`, from framework 206dc07 on. A bench build of this core
  estimated at 46,809 fitted with it at 45,546, about 1,260 less, and met timing with the `clk_2x` setup slack down
  from 4.5 to 0.9 ns. It removes no function, which the levers below it in that file do.

**Logic saved without a change in behaviour** (Yosys, each against the whole; the DE10 keeps its text):

| What | ALMs | Shown by |
|---|---|---|
| `de25/rtl/divider.vhd`, six in the GPU, one in the CPU: one shift register in place of two and a decoder | 128 + 14 | `psx_divider.sh`, a proof for every input |
| Polygon rows: the colour and texture sums once, not twice (x below 0 apart) | 42 | `psx_vram.sh`, pictures and times |
| Polygon edges: one adder each for a step up or down | 36 | the same |
| The four texture tag RAMs: M20K in place of MLAB (`de25/rtl/gpu_pixelpipeline.vhd`) | 386 - 71 | `psx_tagram.sh`, a proof for every input |

The 386 are from the fit of 2026-12-15, as Yosys does not count MLABs, and 71 is the look ahead. The tags take 4 M20K;
that fit had 40 free. The polygon unit uses a quotient from the cycle before `done`, with its lowest bit still the
last division's. The new divider gives that too.

**Not done, as each needs more than a proof of sameness or loses something:**

| What | ALMs | Why not |
|---|---|---|
| The savestate's shadow registers in the CPU and the CD unit (`ss_in`) | up to 567 and 306, Yosys | A load would have to go register by register |
| `texHold`, the wait of texture reads | 154, Yosys, and 2 M20K | Kept: no proof that it is not needed |
| The CPU's cache tags to M20K | 205, fit | The address is made in the same cycle: no look ahead |
| The SPU's voice registers to M20K | 217, fit | The same; the state machine would have to look ahead |
| Savestate-only copies: SPU voice records, CPU registers | 61 and 21, fit | M20K answers a cycle later than the unit expects |
| Three dividers in place of six | about 330, fit | Polygon setup takes longer |
| The CD unit's division of the sector number by 4,500 | 57, fit | A table in M20K needs a cycle more |

## `tb/de25/de10_same.sh` in this repo

Its base, the framework's fcdd6ff, is not in this repo's history. `git fetch --no-tags <a Template_MiSTer clone>
fcdd6ffd5b5158883cea6169a660ac95f9fe4278:refs/worktree/de10_same-base` brings it. The script still cannot pass in a
core's repo: it stops at `Template.sv`, which a core does not have, and compares the core's own files with nothing.
With both left out in a scratch copy, the shared `sys/` text without macros is the base's. Only `sys/sys_top.v` fails,
for `MISTER_SMALL_HRES` and `VGA_OSD_OFF`: this core's older trims, which the framework does not have.

**Framework request.** `de10_same.sh`: skip files that the tree does not have (`git diff --diff-filter=d`), and take a
list of the core's own files to leave out.
