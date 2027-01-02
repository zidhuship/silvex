# Suspending a game and going on from the same frame

What a launcher can do without the engine, what `hold=1` adds, and why a suspended game cannot be written to disk
and opened in another process with this engine. Tried on a base M4 (macOS 27.2): the library tests pass, and in a
sandbox with the processes really stopped for 20 s the window and the Dock icon went and came back and frames went
on afterwards. How much in-game time passes over a long stop was not measured in play.

## What works: the game stopped in memory

A launcher stops every process of the game (SIGSTOP to the script's family and to what else runs from the
engine's folder, Wine's server last) and lets them run again (SIGCONT, Wine's server first). The frame, the
state and every thread stay where they were. It ends with the process: quitting the game, logging out or
restarting the Mac loses it. macOS may move a stopped process's memory to its swap file while other apps
need it, so the first seconds afterwards can stutter.

## What `hold=1` adds: the title's clock stands still

Without help the title finds the whole stop gone by in one frame. It cuts seven of its nine timers to 1/15 s
a frame (`crates/silvex-loader/src/time_step.rs`), so the world moves a fifteenth of a second at most, but
two timers are not cut, and its hang check (`KnownBuild::hang_watchdog`, `crates/silvex-game/src/lib.rs`)
compares heartbeats by the same counter and may end the title after a long stop.

`crates/silvex-hle/src/modules/held_clock.rs` binds the title's `QueryPerformanceCounter` and
`GetTickCount64` (all it imports besides the calendar: `api-ms-win-core-profile-l1-1-0`,
`api-ms-win-core-sysinfo-l1-*`) to the host's less what was held. `hold=1` in the `SILVEX_LIVE` file makes
the clock stand; the file without it lets it go on. The file is now read ten times a second.

| The launcher | The engine |
|---|---|
| writes `hold=1`, waits 0.4 s | logs `SILVEX_HOLD on`; the title runs on at a time that does not move |
| stops the processes | |
| lets them run, then writes the file without `hold` | logs `SILVEX_HOLD off held_ms=<n>`; the clock goes on from where it stood |

`SVX_HOLD=0` leaves the imports with the host. Open, to be seen in a run: that the title reads its frame
time through these two imports and not from the processor's own counter; what its sound does (our mixer and
Core Audio read the host's clocks and are not held); that a wait whose limit passed during the stop does no
harm (they pass after any long stall too).

## Why not a file: three ways, and what each would take

**The title's state, written by the engine at a frame's end.** The loader "runs a title's original x86-64
code natively, inside our process" (`crates/silvex-loader/src/lib.rs`). So the state is not ours: about 130
threads of Wine with their stacks and registers, each wherever it stood, many inside Wine's own waits; the
events, semaphores, locks, files and their numbers in Wine's server, a process of its own; the title's heaps
at addresses a new process does not give again; and pointers into our own objects (every D3D12, audio, input
and storage object the title holds is memory of ours, with Metal objects behind it in the library on the
macOS side). The recorder (`docs/replay.md`, `crates/silvex-gpu/src/replay`) writes the D3D12 calls of one
frame and the memory they read, to draw that picture again without the title. It holds nothing of the
title's own state and gives no start for this. What would be needed: a point at which every thread is known
to stand in the title's code or in a call we can make again; a new process with the same addresses for
image, heaps, stacks and thread blocks; every object of Wine's made again under its old number and in its
old state; every object of ours made again from a description, including what only the GPU holds. That is
the whole of what xb2am's runtime did, with the difference that there every one of these was the runtime's
own table. Here most are Wine's. Not weeks: a different engine.

**The processes themselves, written by macOS.** macOS has no way to write a process to a file and start it
again (nothing like Linux's CRIU). Reading the memory of another process needs the debugger's entitlement;
even with it, what a new process cannot be given back is the windows and the connection to the window
server, Metal's devices, buffers and textures (owned by the graphics driver, named in the process by Mach
ports), Core Audio's, the shared memory and sockets between Wine's processes, and Rosetta's translations,
which the registers of every stopped thread point into.

**As xb2am did.** xb2am ran the title on its own processor (an interpreter and translator, every thread a
record at a block's end), its own scheduler, waits, handles, files, clock and graphics device, and wrote
those tables: 6.8 to 7.3 GB a slot, verified in a second process, a first new frame 80 s after the start, at
about 0.16 rendered frames a second against 22 here. That speed is the price of owning the state. It is the
route that was put down for this engine.

**The nearest things that could be had.** The stopped game above, with the clock held. Beyond it only what
keeps the processes: a Mac that sleeps keeps them, one that restarts does not.
