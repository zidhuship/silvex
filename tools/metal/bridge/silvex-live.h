// SPDX-License-Identifier: GPL-3.0-or-later
// SILVEX_LIVE=<file>: the bridge's part of what the launcher changes during play (crates/silvex-hle/src/live_file.rs
// has the rest). `made=N`, 2 to 10: the most pictures shown for one real frame with SVX_METALFX_FG_FILL=1.
// `filter=edge` or `linear`: a cheaper last step to the screen than the one the title was started with (present-edge.h).
// `up=metalfx`, `fsr3`, `fsr1`, `bicubic` or `bilinear`, and `cas=0` or `1`: how the real frame is made full-size (silvex-upscale.h).
// `detail=0` or `1`: the step after MetalFX (silvex-detail.h).
// `hud=0` to `100`: 0 hides the name and figures completely; 1 to 100 sets opacity in percent (silvex-hud.h).
// `note=text`: a few words for Silvex's counter. Read ten times a second, away from the frame; no file or no line: none.
// `hold=1`: the launcher suspends the game (docs/suspend.md). The window and the Dock icon go, no frame is shown, and
// `SILVEX_HOLD on` says so; without the line they come back and `SILVEX_HOLD off held_ms=N` follows. `SVX_HOLD=0`: never.
#pragma once
static _Atomic int silvex_live_made;            // 0: as many as fit
static _Atomic int present_filter_live;         // also in present-edge.h
static _Atomic int silvex_live_up, silvex_live_cas, silvex_live_detail; // for silvex-upscale.h: one more than the choice, 0: as started
static _Atomic int silvex_live_hud = -1;        // -1: as started, 0: hidden, 1..100: percent
static _Atomic int silvex_live_noted;           // the note's place in silvex_live_notes, 0: none
static char silvex_live_notes[3][24];           // written in turn, so a reader never sees half of one

static _Atomic int silvex_held;                 // 1 while the launcher holds the game: no frame is shown

// A stopped process cannot take its window away or answer a click on its Dock icon, so both go while it still runs: by
// the app's own Hide, which Wine's driver comes back from, and as an app without a place in the Dock. The title's clock
// is held by the reader of the same file in the title's process (crates/silvex-hle/src/modules/held_clock.rs), which
// looks ten times a second; the line that tells the launcher to stop us is written after it has.
static void silvex_hold_ask(int on)
{
    static _Atomic int asked;
    static uint64_t since;
    if (atomic_exchange(&asked, on) == on) return;
    const char *never = getenv("SVX_HOLD");
    if (never && !strcmp(never, "0")) return;
    if (on) {
        since = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        atomic_store(&silvex_held, 1);
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSApp hide:nil];
            [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                if (atomic_load(&silvex_held)) fprintf(stderr, "silvex_metal: SILVEX_HOLD on\n");
            });
        });
    } else {
        unsigned long long held = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - since) / 1000000;
        dispatch_async(dispatch_get_main_queue(), ^{
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
            [NSApp unhide:nil];
            [NSApp activateIgnoringOtherApps:YES];
            atomic_store(&silvex_held, 0);
            fprintf(stderr, "silvex_metal: SILVEX_HOLD off held_ms=%llu\n", held);
        });
    }
}

static int up_named(const char *s)
{
    static const char *names[] = { "metalfx", "fsr3", "fsr1", "bicubic", "bilinear" };
    size_t n = s ? strcspn(s, "\r\n ") : 0;
    for (int i = 0; i < 5; i++) if (n == strlen(names[i]) && !strncmp(s, names[i], n)) return i;
    return -1;
}

static void silvex_live_parse(const char *text)
{
    static int turn;
    int made = 0, filter = 0, up = 0, cas = 0, detail = 0, hud = -1, hold = 0;
    char note[24] = "";
    for (const char *line = text; line && *line; line = strchr(line, '\n') ? strchr(line, '\n') + 1 : NULL) {
        if (!strncmp(line, "made=", 5)) made = atoi(line + 5);
        if (!strncmp(line, "filter=", 7)) filter = !strncmp(line + 7, "edge", 4) ? 3 : !strncmp(line + 7, "linear", 6) ? 1 : 0;
        if (!strncmp(line, "up=", 3)) up = up_named(line + 3) + 1;
        if (!strncmp(line, "cas=", 4)) cas = line[4] == '1' ? 2 : line[4] == '0' ? 1 : 0;
        if (!strncmp(line, "detail=", 7)) detail = line[7] == '1' ? 2 : line[7] == '0' ? 1 : 0;
        if (!strncmp(line, "hud=", 4) && line[4] >= '0' && line[4] <= '9') {
            int v = atoi(line + 4);
            hud = v <= 100 ? v : -1;
        }
        if (!strncmp(line, "hold=", 5)) hold = line[5] == '1';
        if (!strncmp(line, "note=", 5)) snprintf(note, sizeof note, "%.*s", (int)strcspn(line + 5, "\r\n"), line + 5);
    }
    silvex_hold_ask(hold);
    atomic_store(&silvex_live_made, made >= 2 && made <= 10 ? made : 0);
    atomic_store(&silvex_live_up, up); atomic_store(&silvex_live_cas, cas); atomic_store(&silvex_live_detail, detail);
    atomic_store(&silvex_live_hud, hud);
    if (atomic_exchange(&present_filter_live, filter) != filter)
        fprintf(stderr, "silvex_metal: SILVEX_LIVE: %s\n", filter == 3 ? "edge scaling" : filter == 1 ? "linear scaling" : "scaling as started");
    int at = atomic_load(&silvex_live_noted);
    if (!*note) { atomic_store(&silvex_live_noted, 0); return; }
    if (at && !strcmp(silvex_live_notes[at - 1], note)) return;
    turn = (turn + 1) % 3;
    memcpy(silvex_live_notes[turn], note, sizeof note);
    atomic_store(&silvex_live_noted, turn + 1);
}

static void silvex_live_watch(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const char *path = getenv("SILVEX_LIVE");
        if (!path || !*path) return;
        static dispatch_source_t timer;
        static char *kept;
        kept = strdup(path);
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 10, NSEC_PER_SEC / 40);
        dispatch_source_set_event_handler(timer, ^{
            char text[1024] = "";
            FILE *file = fopen(kept, "r");
            if (file) { text[fread(text, 1, sizeof text - 1, file)] = 0; fclose(file); }
            silvex_live_parse(text);
        });
        dispatch_resume(timer);
    });
}

// At each present: a held game shows no new frame. The thread waits here, and is stopped here by the launcher.
static void silvex_hold_wait(void)
{
    silvex_live_watch();
    while (atomic_load(&silvex_held)) usleep(5000);
}
