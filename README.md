# [Playstation](https://en.wikipedia.org/wiki/PlayStation_(console)) for [MiSTer Platform](https://github.com/MiSTer-devel/Main_MiSTer/wiki)

## Hardware Requirements
SDRAM of any size is required.

## Features
* Savestates
* Option for core pause when OSD is open
* Optional manual Memory Card file loading (.MCD)
* CUE+BIN and CHD format support
* Multiple Disc Game support with automatic Lid open/close toggle
* Fast Boot (Skips BIOS)
* Dithering On/Off Toggle
* Bob or Weave Deinterlacing
* Texture Filtering
* 24 Bit rendering
* Widescreen modes
* Screen rotation by 180°
* 8 Mbyte mode(from dev units, mostly for homebrew) 
* Inputs: DualShock, Digital, Analog, Mouse, NeGcon, Wheel, Justifier and Guncon support.
* Native Input support through SNAC
* Old GPU (CXD8514Q)

## Bios
Rename your playstation bios file (e.g. `scph-1001.bin`/`ps-22a.bin` ) and place it in the `./games/PSX/` folder.

```
boot.rom  => US BIOS
boot1.rom => JP BIOS
boot2.rom => EU BIOS
```

You can also place a cd_bios.rom in the same directory as the CD or 1 directory above, to have it uses together with that CD. This can be used for games that depend on a special BIOS beyond usual US,EU,JP.

If you get a black screen with "ED" overlay in upper left corner, either your BIOS files are corrupt or missing or you have no SDRAM module installed.

## Region

Region settings (e.g. Clock, BIOS, CD check) are selected automatically when loading a CD. You can force a different Region in OSD.

## Memory Card

Games that are in their own folder will create it's own memory card in media/fat/saves/psx as <folder name>.sav 

One card can be mounted for each controller slot. Cards are in raw .mcd format. An empty formatted .mcd file is available for [download here](https://github.com/MiSTer-devel/PSX_MiSTer/raw/main/memcard/empty.mcd).

You need to save them either manually in the OSD or turn on autosave. Saving or loading a card will pause the core for a short time.

## CUE+BIN and CHD files

For proper operation, CUE/BIN and CHD game files should be placed in separate folders, with one folder per game. This allows the core to automatically create a dedicated virtual memory card for each game, preventing save data from being shared between different titles.

Additionally, when a new game is selected, the core automatically resets itself, ensuring the game starts correctly without requiring a manual restart.

## Multiple Disc Games

To swap discs while the game is running, all disc files for the game must be placed in the same folder. When a disc change is required, the core will automatically simulate opening and closing the disc lid. Example folder structure of a multi-disc game:

```
/media/fat/games/PSX/Final Fantasy VII (USA)/Final Fantasy VII (USA) (Disc 1).chd
/media/fat/games/PSX/Final Fantasy VII (USA)/Final Fantasy VII (USA) (Disc 2).chd
/media/fat/games/PSX/Final Fantasy VII (USA)/Final Fantasy VII (USA) (Disc 3).chd
```

## Video output

Core can output through HDMI and Analog out.

HDMI also offers a debugging framebuffer mode with support of full VRAM as 1024x512 pixel image(debug only)

Analog out from Direct Video is full 24Bit Color, but from Analog Board will only deliver 18 Bits of color.
You can activate the 24 Bit dithering option to remove color banding in FMVs without decreasing the image quality in 16 bit color ingame.
Do not use with HDMI or you get artifacts!

Fixed Hblank as well as Fixed Vblank can help delivering correct aspect rations and keeping the screen in sync with e.g. shaking animations.
Both also offer crop options for games that depend on CRT viewports to hide artifacts at the edge of the image.

Sync 480i for HDMI will make 480i content run with 240p timings, making it easier for HDMI devices to keep the sync when switching between both modes in games. 
Do not use with VGA/Analog out or you get artifacts!

## Libcrypt

Some games are secured with Libcrypt and will not work if it's not circumvented.

You can provide a .sbi file to do that.
If there is a .sbi file next to a .cue with the same name, it is loaded automatically when mounting the CD image.

## Unsafe options

The core offers various options to improve gameplay for some games, but those options cannot be considered stable through all games.
If you use one or more of these options, the core will warn you every time you start a game.

- 480i to 480p hack: 
Allows to render some games with full 480p resolution, removing interlacing artifacts. Only works for some full 3D 480i titles.

- Turbo: 
Increases CPU, DMA, Memory and GTE performance by ~10%(Low), ~20%(Medium) or 50%(High). Cheats cannot be used while Turbo is on and are disabled automatically.

- Pause when CD slow: 
CD data must be returned in a fixed time frame, otherwise the core will pause until the data has arrived. Disabling this will remove these pauses, but also risk that the game hangs up due to CD data being late.

- PAL 60Hz Hack:
Runs PAL games with 60Hz. PAL Games will often run faster with this hack on. Screen height is limited to 256 lines in this mode, so some games might be cropped.

- CD Fast Seek:
CD will seek the next sector in the minimal possible time. Decreases loading time of games, but some games depend on the long loading times and will crash.

- CD Speed:
Allows to run the CD drive with fixed higher speed to decrease loading times, but some games depend on the long loading times and will crash.
CD will automatically speed down to original speed for FMVs or CD audio playback and back to increased speed in loading areas.
The higher speed rates are more unstable and require proper storage to be usable with bin/cue files reaching higher performance than chd.

- Limit Max CD Speed:
Will hold back any new CD data until the game has processed the last data. 
Mostly useful to prevent CD data overrun when using higher speed modes, leading to overall faster loading times due to less read retries.

- RAM:
8 Mbyte option from development consoles. Only use for homebrew that requires it, otherwise there is a high chance of crashing games.

## Error messages

If there is a recognized problem, an overlay is displayed, showing which error has occured.
You can hide these messages with an OSD option, by default they are on.

List of Errors:
- E2     - CPU exception(only relevant if game shows issues)
- E3..E6 - GPU hangs (e.g. corrupt display list)
- E7     - CPU2VRAM with mask-AND enabled
- E8     - DMA chopping enabled
- E9     - GPU FIFO overflow
- EA     - SPU timeout
- EB     - DMA and CPU interlock error 
- EC     - DMA FIFO overflow
- ED     - CPU Data/Bus request timeout -> will also appear if the BIOS is not found or corrupt or no SDRAM module is installed
- EF     - BusWidth for SPU was set to 8 Bit (but should be 16 bit)

## Debug Options

The debug menu is intended for use by developers only. They don't really serve any purpose for regular users so it's best to leave them at their default setting as a lot of undesirable behavior could occur.

## Pad Options
The following pad types are emulated by the core and can be independently assigned to each port:
- DualShock:
  Switch Digital/Analog mode with mouse/touchpad click or L3+R3+Up/Down or mapable button 
- Digital  
  (ID 0x41) Ten button digital pad.
- Analog  
  (ID 0x73) Twinstick pad.  
- Mouse  
  (ID 0x12) Two button mouse.
- Off  
  Pad unplugged from port.
- GunCon  
  (ID 0x62) GunCon compatible lightgun.
- Justifier  
- NeGcon  
  (ID 0x23) NeGcon compatible racing pad.  
  Primarily developed for dual analog stick usage with the following mapping (genuine NeGcons  
   may work if usb adapters map steering to Left Analog and I/II to Right Analog):
   - Steering -> Left Analog (you can also use a paddle controller for this axis)
   - Circle -> Circle
   - Triangle -> Triangle
   - I -> Right Analog Up, Cross (100% pressed), R2 (100% pressed)
   - II -> Right Analog Down, Rectangle (100% pressed), L2 (100% pressed)
   - L -> L1 (100% pressed)
   - R -> R1
   
SNAC can be selected for each port and will support gamepads and memory cards on the corresponding slot.
When SNAC is enabled for a slot, the emulated gamepad/memory for this slot is disconnected.

## Controller mapping reference
NeGcon based controllers

| DualShock (for reference) | NeGcon | Volume | Pachinko |
|:-------------------------:|:------:|:------:|:--------:|
| D-PAD                     | D-PAD  |        |          |
| RX Axis                   | Twist  | Paddle | Handle   |
| RY Axis                   | I      |        |          |
| LX Axis                   | L1     |        |          |
| LY Axis                   | II     |        |          |
| O                         | A      | B      |          |
| △                         | B      |        |          |
| R1                        | R1     |        |          |
| Start                     | Start  | A      | Button   |

Lightgun
  
| DualShock (for reference) |   Guncon  | Justifier |
|:-------------------------:|:---------:|:---------:|
| O                         | Trigger   | Trigger   |
| Start                     | A (Left)  | Start     |
| X                         | B (Right) | Special   |
  
## Status

Many games working

--

CPU    : 90%
- exception for read in invalid instruction and data area missing

GPU    : 90%
- mask bits not implemented for cpu2vram -> nothing yet found that uses it
- vram2vram read/modify/write race condition when copying to same line

IRQ    : 90%
- irq_SIO missing because unused        

PAD    : 90%
- full configurable multitap missing

Memctrl: register stubs only

SIO    : register stubs only

Timer  : 90%
- accuracy for dotclock and gates timer not tested

GTE    : 90%
- CPU <-> GTE Transfer pipeline delay not fully correct

MDEC   : 90%
- timing slightly too fast (4996/5376)
 
CD     : 90%
- accurate CD access model for correct seek times should be added
- drive and controller logic should be seperated

## DE25-Nano (Terasic, Agilex 5)

This fork also builds the core for the Terasic DE25-Nano, on the DE25 framework from
[mcfbytes/Template_MiSTer `de25-framework`](https://github.com/mcfbytes/Template_MiSTer/tree/de25-framework).
This branch is on the framework's route A ([docs/DE25-VIDEO-INTERFACE.md](docs/DE25-VIDEO-INTERFACE.md)): the HDMI
pixel PLL alone runs from pin V16, which the framework retunes and trims, and every clock the core sees comes from
pin BF23, which nothing moves.
It is a test build. Everything above describes the DE10-Nano core; the DE25 build changes `PSX.sv` only inside
`MISTER_DE25` blocks, and the DE10 project builds the same text as before.

**Build.** Quartus Prime Pro 26.3, in the framework's pinned container; one build at a time:

```sh
de25/tools/fetch-baseline.sh      # once: Altera's baseline at the pinned commit
de25/tools/build.sh PSX_DE25      # writes output_files/PSX_DE25.core.rbf and PSX_DE25.core.json
```

See [`de25/README.md`](de25/README.md) for the steps, the licence variables and the reports.

**Release files.** Each `de25-psx-YYYYMMDD` pre-release carries `PSX_DE25.core.rbf` and its manifest
`PSX_DE25.core.json`. Copy both to `_Console` on a DE25 card under one name: `_Console/PSX_YYYYMMDD.rbf` and
`_Console/PSX_YYYYMMDD.json`. The BIOS goes in `games/PSX`, as on the DE10-Nano.

**Clocks.** The board's PLLs are integer-N from 50 MHz, and the core's are fixed while it runs. All of them take
BF23, so a video mode change or a pixel-clock trim does not reach them.

- Core clocks: cascaded from `pll_up`, a small PLL of the framework's on BF23 (`de25/core_up`): 50 MHz × 249 ÷ 4 ÷
  110 = 28.295455 MHz, then × 79 ÷ 66, 33 and 22 = 33.868802, 67.737603 and 101.606405 MHz. That is 0.05 ppm above
  the DE10's 33.8688 MHz, with the 1:2:3 ratios exact. The `de25-psx-20261206` release ran 11.2 ppm below the DE10
  (297 ÷ 5 ÷ 57, then × 39 ÷ 60, 30 and 20, from the HDMI pixel PLL). One PLL from 50 MHz gets no closer than 432 ppm.
- Video clock, NTSC: 53.693182 MHz (`de25/vid_mhz`), +0.13 ppm against the DE10.
- Video clock, PAL: 53.205128 MHz from a second fixed PLL (`de25/vid_alt_mhz`), +32 ppm against the DE10's
  53.203425 MHz. A glitch-free clock switch picks the rate from the disc's region while the core runs.
- Nine of the device's eleven PLLs are used; the sites are in [docs/DE25_PLL.md](docs/DE25_PLL.md), section 1.1.

**Memory.**

- SDRAM: the board's own 128 MB of 1.8 V SDRAM (two IS42VM16320G-6); no add-on module. CAS latency 2 and the DE10's
  request latency (4, 5 and 2 core cycles for a read, a cache line and a write). SDRAM clock: the 101.6 MHz clock at
  4921 ps, 180 degrees.
- DDRAM2: the fabric-side LPDDR4, the core's own workspace. It holds the GPU's video RAM, the frames the core draws,
  SPU RAM, the memory-card mirrors and rewind. The savestate slots stay in `DDRAM` (HPS memory), where Main reads
  them. The LPDDR4 calibrates at each core load, about 1.2 s, and the core is held in reset until then.

**Missing against the DE10-Nano.**

- No fast-forward, and no debug video-clock retune: both retune the video PLL on the DE10.
- The "DDR3 Framebuffer" debug option garbles the picture. It is off by default and not needed for play.
- HDMI modes other than the 1080p60 family need a host that sends the pixel PLL's counters as route A takes them
  ([docs/DE25-VIDEO-INTERFACE.md](docs/DE25-VIDEO-INTERFACE.md), section 2). Otherwise the picture stays at 148.5 MHz.
- SNAC, analog video and direct video are not built.

**Run on a board.** One DE25-Nano, owner's bench:

- 2026-12-06, the build before the cascade (core clock from one PLL, 432 ppm slow): Castlevania: Symphony of the
  Night (USA) plays with picture and sound; savestates and the memory card work; a PAL disc switches the video clock
  to 53.205 MHz and an NTSC disc back to 53.693 MHz.
- 2026-12-06, the cascade build (tag `de25-psx-20261206`): the same game boots and plays with picture and sound, and
  takes a savestate. MemTest at this core's SDRAM clock, phase and CAS latency ran without an error.
- 2026-12-08, the same build on a freshly written DE25 test card: FMV and play fine, and a memory-card save
  written to the SD card.
- 2026-12-10, route A with the core clocks still at the earlier 11.2 ppm setting (commit `0f40329`): every PLL
  locked and none lost lock; the NTSC frame rate counted against BF23 was 59.8173 Hz, the rate its video clock
  gives.
- 2026-12-15, this build (commit `ce03a4e`) and a bench build of it with clock meters: it loads and every PLL
  locks. Each clock counted against BF23, two runs of 512 windows (43 s each): the core clock 33.868802 MHz, within
  0.01 ppm of its counters, and the video, audio and DDR clocks within 0.01 ppm of theirs. `pll_up` and the
  core's PLLs lost lock in no run. With a development Main that sends route A's video-mode requests, the pixel
  clock followed the core's frame rate under `vsync_adjust=2`.

**Since that build**, none of it built or run on a board yet:

- The framework of 2026-12-23 (Template_MiSTer `152b982`), with the same clocks.
- "480i to 480p Hack" behaves as on the DE10-Nano: in the builds above the vertical crop, "Fixed VBlank" and "Render
  24 Bit" options stayed in force beside it.
- Upstream's `main` at `a6da93c`: 17 fixes to the GPU, DMA, CD, CPU and MDEC. The list, and a game to try for each, is in
  [de25/NOTES.md](de25/NOTES.md).
- DDRAM2 through the framework's low-latency port (`MISTER_DE25_DDRAM2_LL`, `_AP`): 8 to 13 % less drawing time in
  simulation.

Not yet run on the build of 2026-12-15: a game played, savestates and the memory card (run on the builds above), a PAL disc,
more than one board, long sessions.

Framework documents:
[DE25.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25.md),
[de25/README.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/de25/README.md),
[DE25_PLL.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25_PLL.md) (PLL limits and the
cascade),
[DE25-PIXEL-CLOCK.md](https://github.com/mcfbytes/Template_MiSTer/blob/de25-framework/docs/DE25-PIXEL-CLOCK.md).
