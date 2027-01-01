// SPDX-License-Identifier: GPL-3.0-or-later
// Silvex's counter, one box of two lines in the system font: "Silvex FPS - 40" (or "Silvex FG - 40" with frame generation),
// then "CPU - 14%  GPU - 24%". SILVEX_HUD=0 keeps WinMac's own.
// The glyphs are drawn once with AppKit and compiled into the program as 4-bit coverage, so the counter needs no
// texture, and a made frame can repeat it with nothing but the uniform. Lengths are half-points: the pixels of a
// Retina display. In a row's text a set top bit is a quiet label, and '_' is a gap as wide as a digit.
#import <IOKit/IOKitLib.h>
#include "silvex-live.h"
#include "silvex-delay.h"
#define SX_SET " _0123456789%:-SilvexFGPCUhadrstfRwWmoMyHcnguL"
enum { SX_BIG = 46, SX_SMALL = 30, SX_PAD = 24, SX_ROW0 = 56, SX_ROW1 = 40 };
#define SX_MARK 0.75f // the name's size beside the figures'
static float sx_advance[2][sizeof(SX_SET)];

// SILVEX_HUD_LABEL=1: the name in the left corner while another counter, or none, is chosen. Silvex's own has it in its first line. The right
// corner stays free. SILVEX_HUD_OPACITY=0 to 100, or `hud=` in SILVEX_LIVE during play: 0 hides completely, 1..100 sets strength.
static _Atomic int sx_gpu_wanted;
static int silvex_hud_label(void)
{
    static int on = -1;
    if (on < 0) { const char *e = getenv("SILVEX_HUD_LABEL"); on = e && !strcmp(e, "1"); }
    return on;
}
static int silvex_hud_on(void)
{
    static int on = -1;
    if (on < 0) { const char *e = getenv("SILVEX_HUD"); on = !e || strcmp(e, "0") != 0; }
    return on;
}
static int silvex_hud_opacity_env(void)
{
    static int v = -1;
    if (v < 0) {
        const char *e = getenv("SILVEX_HUD_OPACITY");
        if (e && e[0] >= '0' && e[0] <= '9') {
            int n = atoi(e);
            v = n <= 100 ? n : 100;
        } else {
            v = 100;
        }
    }
    return v;
}
static int silvex_hud_opacity_now(void)
{
    silvex_live_watch();
    int live = atomic_load_explicit(&silvex_live_hud, memory_order_relaxed);
    return live >= 0 ? live : silvex_hud_opacity_env();
}

static NSString *const SX_SOURCE = @
    "#ifndef SVX_OUT_COLOUR\n"
    "#define out_colour(c) (c)\n"
    "#endif\n"
    "struct V { float4 position [[position]]; float2 uv; uint name [[flat]]; };\n"
    "struct Hud { float4 rect, inv_target, color; uint count0, fps_chars, count1, count2, count3, bar_on; float bar_frac, bar_w; uchar chars[128]; float2 mark_size; float mark_scale; uint mark0, mark1; float opacity; uint pad[2]; uchar mark[64]; };\n"
    "vertex V sx_vertex(uint id [[vertex_id]], constant Hud &h [[buffer(0)]]) {\n"
    "    bool name = id >= 6; id %= 6;\n"
    "    float2 k = float2(id == 1 || id == 3 || id == 4, id == 2 || id == 4 || id == 5), size = name ? h.mark_size : h.rect.zw;\n"
    "    float scale = name ? h.mark_scale : h.inv_target.w;\n"
    // The name is as far from the top as from the left; rect.y is where the figures start.
    "    float2 px = (name ? h.rect.xx : h.rect.xy) * h.inv_target.w + k * size * scale;\n"
    "    V o; o.position = float4(px.x * h.inv_target.x * 2 - 1, 1 - px.y * h.inv_target.y * 2, 0, 1); o.uv = k * size; o.name = name; return o;\n"
    "}\n"
    "static inline float texel(uint size, uint glyph, int2 p) {\n"
    "    int2 cell = kCell[size];\n"
    "    if (any(p < 0) || any(p >= cell)) return 0;\n"
    "    uint at = kStart[size] + (glyph * uint(cell.y) + uint(p.y)) * uint(cell.x) + uint(p.x);\n"
    "    return float((kInk[at >> 3] >> ((at & 7) * 4)) & 15) / 15;\n"
    "}\n"
    "fragment float4 sx_fragment(V v [[stage_in]], constant Hud &h [[buffer(0)]]) {\n"
    "    if (h.opacity <= 0) discard_fragment();\n"
    "    float2 size2 = v.name ? h.mark_size : h.rect.zw, p = v.uv, mid = size2 * 0.5, q = abs(p - mid) - (mid - 26);\n"
    "    float d = length(max(q, 0)) + min(max(q.x, q.y), 0.0f) - 26;\n"
    "    float inside = clamp(0.5 - d, 0.0f, 1.0f);\n"
    "    if (inside <= 0) discard_fragment();\n"
    "    float rim = smoothstep(-2.5f, -1.0f, d) * mix(0.42f, 0.12f, clamp(p.y / size2.y, 0.0f, 1.0f));\n"
    "    float4 c = float4(mix(float3(0.055), float3(1), rim), (v.name ? 0.42 : 0.66) + 0.2 * rim);\n"
    "    float y = p.y - 16;\n"
    "    uint row = y < 56 ? 0 : 1 + uint((y - 56) / 40), size = row == 0 ? 0 : 1;\n"
    "    if (y >= 0 && row < 4) {\n"
    "        float2 at = float2(p.x - 24, row == 0 ? y : y - 56 - 40 * float(row - 1));\n"
    "        uint n = v.name ? (row == 0 ? h.mark0 : row == 1 ? h.mark1 : 0) : row == 0 ? h.count0 : row == 1 ? h.count1 : row == 2 ? h.count2 : h.count3;\n"
    "        for (uint i = 0; i < n && at.x >= -2; i++) {\n"
    "            uint raw = v.name ? h.mark[row * 32 + i] : h.chars[row * 32 + i], glyph = raw & 127;\n"
    "            float w = kAdvance[size][glyph];\n"
    // Two neighbours can reach into each other's cell by a pixel, so ink is looked for a little past the advance.
    "            if (at.x < w + 2) {\n"
    "                float2 t = at + float2(2, 0) - 0.5; int2 b = int2(floor(t)); float2 f = t - float2(b);\n"
    "                float ink = mix(mix(texel(size, glyph, b), texel(size, glyph, b + int2(1, 0)), f.x),\n"
    "                                mix(texel(size, glyph, b + int2(0, 1)), texel(size, glyph, b + int2(1, 1)), f.x), f.y);\n"
    "                float3 tone = raw & 128 ? float3(0.74, 0.73, 0.70) : row == 0 && !v.name ? h.color.rgb : float3(0.96, 0.95, 0.92);\n"
    "                c = mix(c, float4(tone, 1), ink);\n"
    "            }\n"
    "            at.x -= w;\n"
    "        }\n"
    "    }\n"
    "    return float4(out_colour(c.rgb), c.a * inside * h.opacity);\n"
    "}\n";

// The glyphs of both sizes as Metal source.
static NSString *sx_atlas(void)
{
    NSMutableString *cells = [NSMutableString string], *starts = [NSMutableString string], *advances = [NSMutableString string], *ink = [NSMutableString string];
    size_t total = 0, n = sizeof(SX_SET) - 1;
    uint32_t word = 0;
    for (int s = 0; s < 2; s++) {
        size_t h = s ? SX_ROW1 : SX_ROW0, w = 0;
        NSFont *font = [NSFont monospacedDigitSystemFontOfSize:s ? SX_SMALL : SX_BIG weight:s ? NSFontWeightMedium : NSFontWeightSemibold];
        NSDictionary *look = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: NSColor.whiteColor };
        for (size_t g = 0; g < n; g++) {
            char ch = SX_SET[g] == '_' ? '0' : SX_SET[g];
            sx_advance[s][g] = (float)[[NSString stringWithFormat:@"%c", ch] sizeWithAttributes:look].width;
            w = MAX(w, (size_t)ceilf(sx_advance[s][g]) + 4);
            [advances appendFormat:@"%s%.3ff", g ? "," : (s ? "},{" : "{"), sx_advance[s][g]];
        }
        [cells appendFormat:@"%sint2(%zu,%zu)", s ? "," : "", w, h];
        [starts appendFormat:@"%s%zu", s ? "," : "", total];
        CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
        uint8_t *plane = calloc(w, h);
        CGContextRef context = plane ? CGBitmapContextCreate(plane, w, h, 8, w, gray, (CGBitmapInfo)kCGImageAlphaNone) : NULL;
        CGColorSpaceRelease(gray);
        if (!context) { free(plane); return nil; }
        CGContextSetShouldSmoothFonts(context, false);
        for (size_t g = 0; g < n; g++) {
            memset(plane, 0, w * h);
            if (SX_SET[g] != ' ' && SX_SET[g] != '_') {
                [NSGraphicsContext saveGraphicsState];
                NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
                [[NSString stringWithFormat:@"%c", SX_SET[g]] drawAtPoint:NSMakePoint(2, floor(((double)h - (font.ascender - font.descender)) / 2)) withAttributes:look];
                [NSGraphicsContext restoreGraphicsState];
            }
            for (size_t i = 0; i < w * h; i++, total++) {
                word |= (uint32_t)((plane[i] + 8) / 17) << ((total & 7) * 4);
                if ((total & 7) == 7) { [ink appendFormat:@"%u,", word]; word = 0; }
            }
        }
        CGContextRelease(context);
        free(plane);
    }
    [ink appendFormat:@"%u", word];
    return [NSString stringWithFormat:@"#include <metal_stdlib>\nusing namespace metal;\nconstant int2 kCell[2] = {%@};\nconstant uint kStart[2] = {%@};\n"
            "constant float kAdvance[2][%zu] = {%@}};\nconstant uint kInk[] = {%@};\n", cells, starts, n, advances, ink];
}

// `d` blends as WinMac's counter does. Nil leaves that one in place.
static id<MTLRenderPipelineState> silvex_hud_pipeline(MTLRenderPipelineDescriptor *d, BOOL hdr)
{
    NSError *e = nil;
    NSString *atlas = sx_atlas();
    id<MTLLibrary> library = !atlas ? nil : hdr ? hdr_library([atlas stringByAppendingString:SX_SOURCE], 1, &e)
                                  : [device newLibraryWithSource:[atlas stringByAppendingString:SX_SOURCE] options:nil error:&e];
    d.vertexFunction = [library newFunctionWithName:@"sx_vertex"];
    d.fragmentFunction = [library newFunctionWithName:@"sx_fragment"];
    id<MTLRenderPipelineState> made = d.vertexFunction && d.fragmentFunction ? [device newRenderPipelineStateWithDescriptor:d error:&e] : nil;
    if (!made) fprintf(stderr, "silvex_metal: Silvex counter unavailable: %s\n", e.localizedDescription.UTF8String ?: "no font");
    return made;
}

// The whole Mac's GPU use, as Activity Monitor has it, read twice a second away from the frame. -1: not known.
static _Atomic int sx_gpu = -1;
static void sx_watch_gpu(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        static dispatch_source_t timer;
        timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
        dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, NSEC_PER_SEC / 2, NSEC_PER_SEC / 10);
        dispatch_source_set_event_handler(timer, ^{
            if (!atomic_load_explicit(&sx_gpu_wanted, memory_order_relaxed)) return;
            static double mean = -1;
            static io_service_t service = IO_OBJECT_NULL;
            if (!service) service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"));
            if (!service) return;
            NSDictionary *facts = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR("PerformanceStatistics"), NULL, 0));
            if (![facts isKindOfClass:NSDictionary.class]) {
                IOObjectRelease(service);
                service = IO_OBJECT_NULL;
                return;
            }
            NSNumber *use = facts[@"Device Utilization %"];
            if (![use isKindOfClass:NSNumber.class]) return;
            mean = mean < 0 ? use.doubleValue : mean * 0.6 + use.doubleValue * 0.4;
            atomic_store(&sx_gpu, (int)lround(MIN(100, MAX(0, mean))));
        });
        dispatch_resume(timer);
    });
}

// Adds `text` to a row; returns its width.
static float sx_put_in(uint8_t *chars, int row, uint32_t *n, const char *text, int quiet)
{
    float w = 0;
    for (; *text && *n < 32; text++) {
        const char *at = strchr(SX_SET, *text);
        uint8_t g = at ? (uint8_t)(at - SX_SET) : 0;
        chars[32 * row + (*n)++] = g | (quiet ? 0x80 : 0);
        w += sx_advance[row ? 1 : 0][g];
    }
    return w;
}

static float sx_put(struct fps_hud_uniform *hud, int row, uint32_t *n, const char *text, int quiet) { return sx_put_in(hud->chars, row, n, text, quiet); }

// `real`: frames the title rendered a second, `shown`: those and the made ones, below 0 when none are being made.
static void silvex_fill_hud(struct fps_hud_uniform *hud, double real, double shown, double cpu)
{
    char text[32];
    memset(hud, 0, sizeof *hud);
    // SVX_METAL_HUD_SCALE=1 to 6, as for WinMac's counter: 2 is its normal size.
    static float scale;
    if (!scale) { const char *e = getenv("SVX_METAL_HUD_SCALE"); int v = e ? atoi(e) : 0; scale = v >= 1 && v <= 6 ? (float)v / 2 : 1; }
    hud->rect[0] = hud->rect[1] = 24;
    hud->inv_target[2] = 2;
    hud->inv_target[3] = scale;
    int opacity = silvex_hud_opacity_now();
    if (opacity <= 0) {
        atomic_store_explicit(&sx_gpu_wanted, 0, memory_order_relaxed);
        return; // hidden completely: both rectangles stay empty and GPU polling pauses
    }
    hud->opacity = (float)opacity / 100.0f;
    if (silvex_hud_label() && !fps_overlay_enabled()) {
        float w = sx_put_in(hud->mark, 0, &hud->mark0, "Silvex Launcher", 0);
        hud->mark_size[0] = ceilf(w) + 2 * SX_PAD;
        hud->mark_size[1] = 32 + SX_ROW0;
        hud->mark_scale = scale * SX_MARK;
    }
    if (!fps_overlay_enabled()) {
        atomic_store_explicit(&sx_gpu_wanted, 0, memory_order_relaxed);
        return; // the figures' rectangle stays empty
    }
    atomic_store_explicit(&sx_gpu_wanted, 1, memory_order_relaxed);
    sx_watch_gpu();
    int made = shown >= 0;
    double rate = made ? shown : real;
    float w0 = sx_put(hud, 0, &hud->count0, made ? "Silvex FG - " : "Silvex FPS - ", 1);
    if (rate >= 0) snprintf(text, sizeof text, "%d", (int)lround(MIN(rate, 999))); else snprintf(text, sizeof text, "--");
    w0 += sx_put(hud, 0, &hud->count0, text, 0);
    float w1 = 0;
    for (int i = 0; i < 2; i++) {
        int value = i ? atomic_load(&sx_gpu) : cpu >= 0 ? (int)lround(MIN(cpu, 100)) : -1;
        w1 += sx_put(hud, 1, &hud->count1, i ? "  GPU - " : "CPU - ", 1);
        if (value < 0) snprintf(text, sizeof text, "--"); else snprintf(text, sizeof text, "%d%%%s", value, value < 10 ? "_" : "");
        w1 += sx_put(hud, 1, &hud->count1, text, 0);
    }
    hud->rect[2] = ceilf(MAX(w0, w1)) + 2 * SX_PAD;
    hud->rect[3] = 32 + SX_ROW0 + SX_ROW1;
    // Made frames in Silvex's light blue; the title's own rate in white.
    hud->color[0] = made ? 0.62f : 0.96f; hud->color[1] = made ? 0.70f : 0.95f; hud->color[2] = made ? 1.0f : 0.92f; hud->color[3] = 1;
}
