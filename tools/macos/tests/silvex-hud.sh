#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Silvex's counter ("Silvex FPS - 12" or "Silvex FG - 48", above "CPU - 40%  GPU - --"), its name alone when asked
# (SILVEX_HUD_LABEL=1), in the left corner for SDR and HDR10 output: one box at a time, nothing on the right, hidden
# completely with SILVEX_HUD_OPACITY=0 or `hud=0` in SILVEX_LIVE (no pixels, GPU polling paused).
# TEST_PICTURE=<folder> keeps the pictures.
set -eu
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/silvex-hud.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
python3 - "$ROOT/tools/metal/bridge" "$TMP/parts.h" <<'PY'
import sys
b,o=sys.argv[1:]
l=open(b+'/layer-hud.h').read(); h=open(b+'/hdr.h').read()
i=l.index('struct fps_hud_uniform {'); s=l[i:l.index('};',i)+2]
i=h.index('static NSString *const OUT_COLOUR_SOURCE'); c=h[i:h.index('";\n',i)+3]
open(o,'w').write(s+'\n'+c)
PY
cat > "$TMP/t.m" <<'M'
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <ImageIO/ImageIO.h>
#include <stdatomic.h>
static id<MTLDevice> device;
#include "parts.h"
static id<MTLLibrary> hdr_library(NSString *s, int out, NSError **e)
{
    MTLCompileOptions *o = [MTLCompileOptions new];
    o.preprocessorMacros = @{ @"HDR_OUT": @(out), @"PAPER_WHITE": @"203.0f", @"LAYER_SCALE": @"1.0f" };
    return [device newLibraryWithSource:[OUT_COLOUR_SOURCE stringByAppendingString:s] options:o error:e];
}
#define silvex_live_h
static _Atomic int silvex_live_noted, silvex_live_hud = -1, silvex_delay_last;
static const char *silvex_live_notes[1] = { "Cool" };
static void silvex_live_watch(void) {}
static int fps_overlay_enabled(void) { return !getenv("NO_FIGURES"); }
static int silvex_hud;
#include "hud.h"
static BOOL row_is(const uint8_t *chars, uint32_t n, const char *want)
{
    if (n != strlen(want)) return NO;
    for (uint32_t i = 0; i < n; i++) if (SX_SET[chars[i] & 127] != want[i]) return NO;
    return YES;
}
int main(int c, char **v)
{ @autoreleasepool {
    device = MTLCreateSystemDefaultDevice();
    BOOL hdr = !strcmp(v[1], "hdr"), label = silvex_hud_label();
    BOOL fg = !getenv("NO_FG");
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    MTLPixelFormat f = hdr ? MTLPixelFormatRGB10A2Unorm : MTLPixelFormatRGBA8Unorm;
    d.colorAttachments[0].pixelFormat = f;
    d.colorAttachments[0].blendingEnabled = YES;
    d.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
    d.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
    id<MTLRenderPipelineState> p = silvex_hud_pipeline(d, hdr);
    if (!p) return 1;
    for (const char *s = "Silvex Launcher FPS - FG - CPU - GPU -"; *s; s++) if (!strchr(SX_SET, *s)) return 2;
    struct fps_hud_uniform u;
    if (getenv("LIVE")) atomic_store(&silvex_live_hud, atoi(getenv("LIVE")));
    silvex_fill_hud(&u, 12, fg ? 48 : -1, 40);
    int expected_opacity = getenv("LIVE") ? atoi(getenv("LIVE")) : silvex_hud_opacity_env();
    BOOL hidden = expected_opacity == 0;
    BOOL show_label = !hidden && label && !fps_overlay_enabled();
    BOOL show_figs = !hidden && fps_overlay_enabled();
    if (hidden && (u.rect[2] || u.rect[3] || u.mark_size[0] || u.mark_size[1] || atomic_load(&sx_gpu_wanted))) return 3;
    if ((u.mark0 == 15 && u.mark1 == 0) != show_label || (u.count0 > 0) != show_figs || u.count2 || u.count3) return 3;
    if (show_figs && !row_is(u.chars, u.count0, fg ? "Silvex FG - 48" : "Silvex FPS - 12")) return 3;
    if (show_figs && !row_is(u.chars + 32, u.count1, "CPU - 40%  GPU - --")) return 3;
    if (atomic_load(&sx_gpu_wanted) != (show_figs ? 1 : 0)) return 3;
    enum { W = 1200, H = 400 };
    u.inv_target[0] = 1.0f / W; u.inv_target[1] = 1.0f / H;
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:f width:W height:H mipmapped:NO];
    td.usage = MTLTextureUsageRenderTarget; td.storageMode = MTLStorageModeShared;
    id<MTLTexture> t = [device newTextureWithDescriptor:td];
    MTLRenderPassDescriptor *r = [MTLRenderPassDescriptor renderPassDescriptor];
    r.colorAttachments[0].texture = t; r.colorAttachments[0].loadAction = MTLLoadActionClear; r.colorAttachments[0].storeAction = MTLStoreActionStore;
    r.colorAttachments[0].clearColor = MTLClearColorMake(0.2, 0.3, 0.25, 1);
    id<MTLCommandBuffer> cb = [[device newCommandQueue] commandBuffer];
    id<MTLRenderCommandEncoder> e = [cb renderCommandEncoderWithDescriptor:r];
    [e setRenderPipelineState:p];
    [e setVertexBytes:&u length:sizeof u atIndex:0]; [e setFragmentBytes:&u length:sizeof u atIndex:0];
    [e drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:12];
    [e endEncoding]; [cb commit]; [cb waitUntilCompleted];
    if (cb.error) return 4;
    NSMutableData *px = [NSMutableData dataWithLength:W * H * 4];
    [t getBytes:px.mutableBytes bytesPerRow:W * 4 fromRegion:MTLRegionMake2D(0, 0, W, H) mipmapLevel:0];
    const uint32_t *q = px.bytes;
    int name = 0, figures = 0, right = 0;
    long strength = 0;
    for (int y = 0; y < H; y++) for (int x = 0; x < W; x++) {
        uint32_t a = q[y * W + x], b = q[W * H - 1];
        if (a == b) continue;
        if (x > 500) right++; else if (show_label) name++; else figures++;
        strength += labs((long)(hdr ? a >> 10 & 1023 : a >> 8 & 255) - (long)(hdr ? b >> 10 & 1023 : b >> 8 & 255));
    }
    printf("silvex-hud: %s: name %d pixels, figures %d, right %d, strength %ld\n", v[1], name, figures, right, strength);
    if ((name > 6000) != show_label || (figures > 9000) != show_figs || right) return 5;
    if (hidden && (name || figures || strength)) return 5;
    if (getenv("STRENGTH")) { FILE *o = fopen(getenv("STRENGTH"), "w"); fprintf(o, "%ld", strength); fclose(o); }
    if (c > 2) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGContextRef g = CGBitmapContextCreate(px.mutableBytes, W, H, 8, W * 4, cs, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
        CGImageRef im = CGBitmapContextCreateImage(g);
        CGImageDestinationRef to = CGImageDestinationCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:@(v[2])], CFSTR("public.png"), 1, NULL);
        CGImageDestinationAddImage(to, im, NULL); CGImageDestinationFinalize(to);
    }
    return 0;
} }
M
# The counter's own source, without the two parts the test stands in for.
sed '/silvex-live.h"/d; /silvex-delay.h"/d' "$ROOT/tools/metal/bridge/silvex-hud.h" > "$TMP/hud.h"
clang -fobjc-arc -w -I"$TMP" "$TMP/t.m" -framework AppKit -framework Metal -framework IOKit -framework ImageIO -o "$TMP/t"
for out in sdr hdr; do
    for label in 0 1 name none; do
        set --
        case "$label" in
            name) set -- NO_FIGURES=1 ;;
            none) set -- NO_FIGURES=1 ;;
        esac
        lbl=0
        case "$label" in
            1|name) lbl=1 ;;
        esac
        env "$@" SILVEX_HUD_LABEL=$lbl "$TMP/t" $out ${TEST_PICTURE:+"$TEST_PICTURE/$out-$label.png"} || { echo "silvex-hud: $out label $label failed ($?)" >&2; exit 1; }
    done
    env NO_FG=1 SILVEX_HUD_LABEL=0 "$TMP/t" $out ${TEST_PICTURE:+"$TEST_PICTURE/$out-fps.png"} || { echo "silvex-hud: $out fps failed ($?)" >&2; exit 1; }
done
# 0 hides completely (from the start or live); live 100 restores full strength; 15 percent still works for direct callers.
for out in sdr hdr; do
    say() { file=$1; shift; env SILVEX_HUD_LABEL=1 STRENGTH="$TMP/$file" "$@" "$TMP/t" $out ${TEST_PICTURE:+"$TEST_PICTURE/$out-$file.png"} >/dev/null || { echo "silvex-hud: $out $file failed ($?)" >&2; exit 1; }; }
    say full A=1; say zero SILVEX_HUD_OPACITY=0; say livezero LIVE=0; say faint SILVEX_HUD_OPACITY=15; say live LIVE=15; say back SILVEX_HUD_OPACITY=0 LIVE=100
    full=$(cat "$TMP/full") faint=$(cat "$TMP/faint")
    echo "silvex-hud: $out: strength $full, zero $(cat "$TMP/zero"), faded $faint"
    [ "$(cat "$TMP/zero")" = 0 ] && [ "$(cat "$TMP/livezero")" = 0 ] && [ "$(cat "$TMP/back")" = "$full" ] &&
        [ "$faint" -gt $((full * 11 / 100)) ] && [ "$faint" -lt $((full * 19 / 100)) ] && [ "$(cat "$TMP/live")" = "$faint" ] ||
        { echo "silvex-hud: $out: wrong opacity/hide" >&2; exit 1; }
done
echo "silvex-hud: ok"
