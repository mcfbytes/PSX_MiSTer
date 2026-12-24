# Notes: the PSX core on the DE25-Nano

Why things are as they are in this branch, what is estimated, and what to try on a board. The build and its board runs
are in the README's section "DE25-Nano". Nothing here has been built or run on a board since the merge of a6da93c.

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
  Drawn as fast as it goes it can differ from it on every port, and on the DE10 too: see the next section.

### Pictures that depend on the memory's speed: upstream's, kept

`tb/de25/psx_vram.sh order` draws the same lists with upstream's `rtl/` (a6da93c) and this one's. The DE10's memory is a
model: 10 `clk_2x` cycles (148 ns) to the first word and 16.5 ns a write, from the DE10-Nano row of
`docs/DE25-DDR-LATENCY.md` (172 ns for four words at 125 MHz). "Busy" adds 0 to 20 cycles to each read, which is a guess.
64-bit words of 131,072 that differ, 16 seeds of 80 commands:

| Run | Words from ideal memory | Seeds that differ | Words from "held" (below) | Early words, copy / texture |
|---|---|---|---|---|
| Upstream's text, ideal memory (1 cycle) | 0 | 0 | 383 | 931 / 4 |
| Upstream's text, DE10 model | 217 | 6 | 372 | 983 / 7 |
| Upstream's text, DE10 model, busy | 183 | 7 | 347 | 1198 / 7 |
| This text, ideal memory | 0 | 0 | 383 | 931 / 4 |
| This text, `ddr_axi4` | 355 | 6 | 525 | 1474 / 8 |
| This text, `ddr_ll` | 289 | 6 | 445 | 1379 / 6 |
| This text, `ddr_ll`, `_AP` | 343 | 6 | 496 | 1515 / 5 |

- **Cause.** GP0(80h), a copy inside video RAM, waits for an empty write queue before its first row only
  (`gpu_vram2vram.vhd`, `REQUESTFIRST`). The read of each later row can overtake the last pixels of the row before.
  That matters when the target is one row below the source and overlaps it: the row read is the one just written.
- **Proof.** The bench counts the words read while the core still holds pixels for them. Nearly all belong to copies.
  In a test copy of the core in which each row of a copy and each texture fetch waits for the queue ("held"), the
  pictures on ideal memory, the DE10 model and `ddr_ll` are the same to the bit. So neither port reorders anything.
- **Textures.** A texture fetch does not wait either: upstream says so in `gpu_pixelpipeline.vhd` and leaves it for
  speed. It was early a few times. In one seed, with no early copy, that changed 6 to 11 words, on the DE10 model too.
- **Amount.** Slower memory leaves more pixels in the queue. Against "held", `ddr_ll` has about a fifth more wrong words
  than the DE10 model and `ddr_axi4` two fifths more. In seed 1 `ddr_ll` had 32, the DE10 model 0 and the busy one 6.
- **Kept as upstream has it.** Waiting would change what the DE10 draws, and it costs drawing time: 10.2 ms for 6.5 on
  ideal memory with both waits.
- **In a game.** GP0(80h) onto itself one row down: a few wrong pixels at the end of a row, repeated in the rows below.
  GP0(20h-7Fh) with a texture that was drawn just before, with no copy, fill or GP0(A0h) between: a few old texels. Other
  copies cannot show it. No game that shows either is known here, and none was looked for.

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
  over the device in the normal mode.
- **The fallback: `OPTIMIZATION_MODE "AGGRESSIVE AREA"`**, a comment in `PSX_DE25.qsf`. A bench build of this core
  estimated at 46,809 fitted with it at 45,546, about 1,260 less, and met timing with the `clk_2x` setup slack down from
  4.5 to 0.9 ns. It removes no function, which the levers below it in that file do.
