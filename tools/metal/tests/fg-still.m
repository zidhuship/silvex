// SPDX-License-Identifier: GPL-3.0-or-later
// Compare the raw search result before median filtering can hide a changed vector.
#import <Metal/Metal.h>
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#define FG_FLOW_SOURCE original
#define FG_SETTLE_SOURCE oldSettle
#define fg_settle_mode oldMode
#include "before.h"
#undef FG_FLOW_SOURCE
#undef FG_SETTLE_SOURCE
#undef fg_settle_mode
#include "../bridge/fg-settle-source.h"

static void check(bool ok, const char *what)
{
    if (!ok) { fprintf(stderr, "Failed: %s\n", what); exit(1); }
}

static id<MTLComputePipelineState> search(id<MTLDevice> device, NSString *src)
{
    NSError *error = nil;
    id<MTLLibrary> lib = [device newLibraryWithSource:src options:nil error:&error];
    MTLFunctionConstantValues *v = [MTLFunctionConstantValues new];
    int radius = 4;
    bool top = false, finest = true;
    [v setConstantValue:&radius type:MTLDataTypeInt atIndex:0];
    [v setConstantValue:&top type:MTLDataTypeBool atIndex:1];
    [v setConstantValue:&finest type:MTLDataTypeBool atIndex:2];
    id<MTLFunction> f = [lib newFunctionWithName:@"search" constantValues:v error:&error];
    id<MTLComputePipelineState> p = f ? [device newComputePipelineStateWithFunction:f error:&error] : nil;
    if (!p) fprintf(stderr, "%s\n", error.localizedDescription.UTF8String);
    check(p && p.maxTotalThreadsPerThreadgroup >= 64, "search pipeline");
    return p;
}

static id<MTLTexture> texture(id<MTLDevice> d, int w, int h, MTLPixelFormat fmt, void *data)
{
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt width:w height:h mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = data ? MTLTextureUsageShaderRead : MTLTextureUsageShaderWrite;
    id<MTLTexture> t = [d newTextureWithDescriptor:desc];
    check(t != nil, "texture");
    if (data) [t replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:data
                   bytesPerRow:w * (fmt == MTLPixelFormatR8Unorm ? 1 : 4)];
    return t;
}

static double run(id<MTLCommandQueue> queue, id<MTLComputePipelineState> p, id<MTLTexture> __strong *textures)
{
    @autoreleasepool {
        id<MTLCommandBuffer> cb = [queue commandBuffer];
        id<MTLComputeCommandEncoder> ce = [cb computeCommandEncoder];
        [ce setComputePipelineState:p];
        for (int i = 0; i < 4; i++) [ce setTexture:textures[i] atIndex:i];
        [ce setThreadgroupMemoryLength:128 atIndex:0];
        [ce setThreadgroupMemoryLength:512 atIndex:1];
        [ce setThreadgroupMemoryLength:16 atIndex:2];
        [ce dispatchThreadgroups:MTLSizeMake(textures[3].width,textures[3].height,1)
            threadsPerThreadgroup:MTLSizeMake(64,1,1)];
        [ce endEncoding];
        [cb commit];
        [cb waitUntilCompleted];
        check(cb.status == MTLCommandBufferStatusCompleted, "dispatch");
        return (cb.GPUEndTime - cb.GPUStartTime) * 1e6;
    }
}

static uint8_t noise(int x, int y)
{
    uint32_t v = (uint32_t)x * 0x9e3779b9u + (uint32_t)y * 0x85ebca6bu;
    v = (v ^ (v >> 16)) * 0x45d9f3bu;
    return (uint8_t)(v >> 24);
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        bool timing = argc == 2 && !strcmp(argv[1], "timing");
        check(timing || (argc == 2 && !strcmp(argv[1], "verify")), "use verify or timing");
        id<MTLDevice> d = MTLCreateSystemDefaultDevice();
        id<MTLCommandQueue> queue = [d newCommandQueue];
        check(queue && ![original isEqualToString:FG_FLOW_SOURCE], "device or unchanged source");
        id<MTLComputePipelineState> ps[] = {search(d,original), search(d,FG_FLOW_SOURCE)};
        fprintf(stderr, "%s, finest search only\n", d.name.UTF8String);
        const char *names[] = {"still","shift","periodic","fraction","noise","max-tie","partial","tiny"};
        if (timing) puts("case,order,t0_us,t1_us,t2_us,t3_us");
        for (int k = 0; k < (timing ? 6 : 8); ++k) @autoreleasepool {
            int w = k == 7 ? 1 : k == 6 ? 479 : 960, h = k == 7 ? 1 : k == 6 ? 269 : 540;
            int nx = (w + 7) / 8, ny = (h + 7) / 8, bytes = nx * ny * 4;
            uint8_t *a = malloc(w*h), *b = malloc(w*h);
            int16_t *guess = malloc(bytes);
            uint32_t *first = malloc(bytes), *next = malloc(bytes);
            check(a && b && guess && first && next, "allocation");
            for (int y = 0; y < h; ++y) for (int x = 0; x < w; ++x) {
                int i = y*w+x;
                a[i] = noise(x,y);
                b[i] = noise(x-11,y+6);
                if (!k) b[i] = a[i];
                if (k == 2) a[i] = b[i] = ((x+y)&3)*85;
                if (k == 3) b[i] = (b[i]+noise(x-12,y+6))/2;
                if (k == 4) b[i] = noise(x+231,y-88);
                if (k == 5) { a[i] = 255; b[i] = 0; }
            }
            for (int i = 0; i < nx*ny; ++i) {
                guess[2*i] = k == 4 ? i%61-30 : 12;
                guess[2*i+1] = k == 4 ? i%31-15 : -7;
            }
            id<MTLTexture> t[] = {texture(d,w,h,MTLPixelFormatR8Unorm,a), texture(d,w,h,MTLPixelFormatR8Unorm,b),
                                  texture(d,nx,ny,MTLPixelFormatRG16Sint,guess), texture(d,nx,ny,MTLPixelFormatRG16Sint,NULL)};
            if (timing) {
                for (int i=0; i<6; i++) run(queue,ps[i&1],t);
                for (int i=0; i<30; i++) {
                    const char *order = i%5 == 4 ? "AAAA" : i%2 ? "BAAB" : "ABBA";
                    printf("%s,%s",names[k],order);
                    for (int j=0; j<4; j++) {
                        double us = run(queue,ps[order[j]=='B'],t);
                        check(us > 0, "GPU timestamp");
                        printf(",%.3f",us);
                    }
                    puts("");
                }
            } else {
                for (int i = 0; i < 5; i++) {
                    memset(next, 0x55 + i, bytes);
                    [t[3] replaceRegion:MTLRegionMake2D(0,0,nx,ny) mipmapLevel:0 withBytes:next bytesPerRow:nx*4];
                    run(queue,ps[i != 0],t);
                    [t[3] getBytes:(i ? next : first) bytesPerRow:nx*4 fromRegion:MTLRegionMake2D(0,0,nx,ny) mipmapLevel:0];
                    if (i) check(!memcmp(first,next,bytes), names[k]);
                }
                if (k == 0 || k == 2 || k == 5 || k == 7)
                    for (int i=0; i<nx*ny; i++) check(first[i]==0, "zero motion must win ties");
                if (k == 1) check(first[nx*8+8] == (11u | (uint32_t)(uint16_t)-6 << 16), "translation");
                printf("%s %dx%d: %d vectors identical in four passes\n",names[k],w,h,nx*ny);
            }
            free(first); free(next); free(a); free(b); free(guess);
        }
    }
    return 0;
}
