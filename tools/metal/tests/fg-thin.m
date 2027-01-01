// SPDX-License-Identifier: GPL-3.0-or-later
// Offscreen Smart 2x. Both variants use the production shader sources, bindings
// and six flow levels. No game assets, frame capture or window are needed.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include <math.h>

#include "../fg-projection/projected.h"
typedef uint64_t u64;
enum { W = 1920, H = 1080 };
static id<MTLDevice> device;
static id<MTLResidencySet> resident;
static void make_resident(id<MTLAllocation> a) { [resident addAllocation:a]; }
static void defer_unresident(id<MTLAllocation> a) { [resident removeAllocation:a]; }
static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }
#include "../bridge/fg-settle.h"

static void flowCheck(bool ok, const char *why) {
    if (!ok) { fprintf(stderr,"FAIL %s\n",why); exit(2); }
}

static id<MTL4CommandQueue> queue;
static id<MTL4CommandAllocator> allocator;
static id<MTL4ArgumentTable> bindings;
static id<MTLComputePipelineState> variants[2], aroundPSO[2], projectPSO[2], cameraPSO[2];
static id<MTLTexture> current,previous,ui,result,depth,mv,oldM;
static id<MTLBuffer> constants,stage,atlas,camera;
static id<MTLTexture> historyCopy;
static id<MTLTexture> texture(MTLPixelFormat fmt,BOOL output) {
    MTLTextureDescriptor *d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt width:W height:H mipmapped:NO];
    d.usage=MTLTextureUsageShaderRead | (output ? MTLTextureUsageShaderWrite : 0);
    d.storageMode = output ? MTLStorageModePrivate : MTLStorageModeShared;
    id<MTLTexture> t = [device newTextureWithDescriptor:d];
    flowCheck(t != nil,"texture");
    make_resident(t);
    return t;
}

static id<MTLBuffer> shared(NSUInteger bytes) {
    id<MTLBuffer> b = [device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    flowCheck(b != nil,"buffer");
    memset(b.contents,0,bytes);
    make_resident(b);
    return b;
}

static void setup(BOOL verify) {
    device = MTLCreateSystemDefaultDevice();
    queue = [device newMTL4CommandQueue];
    allocator = [device newCommandAllocator];
    MTL4ArgumentTableDescriptor *d = [MTL4ArgumentTableDescriptor new];
    d.maxBufferBindCount = 8;
    d.maxTextureBindCount = 8;
    d.initializeBindings = YES;
    bindings = [device newArgumentTableWithDescriptor:d error:NULL];
    resident = [device newResidencySetWithDescriptor:[MTLResidencySetDescriptor new] error:NULL];
    flowCheck(queue && allocator && bindings && resident,"Metal 4 setup");
    setenv("SVX_METALFX_FG_FLOW_DIV","2",1);
    setenv("SVX_METALFX_FG_SETTLE","1",1);
    for (int b=0; b<2; b++) {
        setenv("SVX_METALFX_FG_THIN", b ? "1" : "0", 1);
        fg_project_pso=nil; // recompile with the switch, before creating any command buffers
        flowCheck(fg_project_compile(device) && fg_settle_pso && fg_around_pso,"compile");
        cameraPSO[b]=fg_camera_pso;
        projectPSO[b]=fg_project_pso;
        variants[b]=fg_settle_pso;
        aroundPSO[b]=fg_around_pso;
    }
    flowCheck(fg_flow_init(W,H,W*H) && fg_flow_levels()==6,"flow");
    fprintf(stderr,"%s, %dx%d, 6 levels, t=0.5\n",device.name.UTF8String,W,H);
    constants=shared(768);
    FGProjectParams args={W,H,W,H,1,1,1,3,935,1.0f/935,1,.5f};
    uint32_t fl[]={(uint32_t)fg_flow_vec[0][0].width,(uint32_t)fg_flow_vec[0][0].height,2,3};
    memcpy(constants.contents,&args,sizeof args);
    memcpy((char *)constants.contents+512,fl,sizeof fl);
    camera=[device newBufferWithLength:256 options:MTLResourceStorageModePrivate];
    atlas=[device newBufferWithLength:W*H*4 options:MTLResourceStorageModePrivate];
    flowCheck(camera && atlas,"projection buffers");
    make_resident(camera); make_resident(atlas);
    if (verify) stage=shared(W*H*12+256);
    current=texture(MTLPixelFormatRGBA8Unorm,NO);
    previous=texture(MTLPixelFormatRGBA8Unorm,NO);
    ui=texture(MTLPixelFormatRGBA8Unorm,NO);
    result=texture(MTLPixelFormatRGBA8Unorm,YES);
    depth=texture(MTLPixelFormatR32Float,NO);
    mv=texture(MTLPixelFormatRG16Float,NO);
    oldM=texture(MTLPixelFormatRG16Float,NO);
    historyCopy=texture(MTLPixelFormatRG16Float,YES);
    [resident commit];
}

// Retain exactly the same history input on each repeat. Include the history
// copy in GPU timings, but read the image and neighbourhood back only in verify.
static double run(int b, BOOL verify) {
    BOOL hasHistory=(((uint32_t*)constants.contents)[7]&1)!=0;
    id<MTLTexture> prevMotion=hasHistory ? oldM : mv;
    fg_settle_pso=variants[b];
    dispatch_semaphore_t done=dispatch_semaphore_create(0);
    __block double micros=0;
    __block BOOL success=NO;
    [allocator reset];
    id<MTL4CommandBuffer> cb=[device newCommandBuffer];
    [cb beginCommandBufferWithAllocator:allocator];
    [cb useResidencySet:resident];
    id<MTL4ComputeCommandEncoder> c=[cb computeCommandEncoder];
    flowCheck(c!=nil,"encoder");
    [c fillBuffer:atlas range:NSMakeRange(0,atlas.length) value:0];
    [c barrierAfterEncoderStages:MTLStageBlit beforeEncoderStages:MTLStageDispatch
        visibilityOptions:MTL4VisibilityOptionDevice];
    [c setArgumentTable:bindings];
    MTLSize shape=MTLSizeMake(16,8,1), size=MTLSizeMake(W,H,1);
    void (^bind)(void)=^{
        [bindings setTexture:depth.gpuResourceID atIndex:0];
        [bindings setTexture:mv.gpuResourceID atIndex:1];
        [bindings setTexture:depth.gpuResourceID atIndex:6];
        [bindings setTexture:prevMotion.gpuResourceID atIndex:7];
        [bindings setAddress:atlas.gpuAddress atIndex:0];
        [bindings setAddress:constants.gpuAddress atIndex:1];
        [bindings setAddress:camera.gpuAddress atIndex:2];
    };
    void (^const beside[FG_BESIDE])(void)={
        ^{
            [c setComputePipelineState:cameraPSO[b]]; bind();
            [c dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(128,1,1)];
        },
        ^{
            [c setComputePipelineState:projectPSO[b]]; bind();
            [c dispatchThreads:size threadsPerThreadgroup:shape];
        },
        ^{
            [c setComputePipelineState:aroundPSO[b]]; bind();
            [bindings setAddress:fg_flow_around.gpuAddress atIndex:3];
            [c dispatchThreads:size threadsPerThreadgroup:shape];
        }
    };
    fg_flow_encode(c,bindings,current,previous,mv,constants.gpuAddress+16,beside);
    bind();
    [bindings setAddress:fg_flow_around.gpuAddress atIndex:0];
    [bindings setAddress:fg_flow_field.gpuAddress atIndex:3];
    [bindings setAddress:fg_flow_scene.gpuAddress atIndex:4];
    [bindings setAddress:constants.gpuAddress+512 atIndex:5];
    [c setComputePipelineState:fg_settle_pso];
    [bindings setTexture:current.gpuResourceID atIndex:2];
    [bindings setTexture:previous.gpuResourceID atIndex:3];
    [bindings setTexture:ui.gpuResourceID atIndex:4];
    [bindings setTexture:result.gpuResourceID atIndex:5];
    [c dispatchThreads:size threadsPerThreadgroup:shape];
    [c barrierAfterEncoderStages:MTLStageDispatch beforeEncoderStages:MTLStageBlit
        visibilityOptions:MTL4VisibilityOptionDevice];
    [c copyFromTexture:mv toTexture:historyCopy];
    if (verify){
        [c copyFromTexture:result sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
           sourceSize:size toBuffer:stage destinationOffset:0 destinationBytesPerRow:W*4
           destinationBytesPerImage:W*H*4];
        [c copyFromBuffer:fg_flow_around sourceOffset:0 toBuffer:stage destinationOffset:W*H*4+256 size:W*H*8];
        [c copyFromBuffer:fg_flow_scene sourceOffset:0 toBuffer:stage destinationOffset:W*H*4 size:256];
    }
    [c endEncoding];
    [cb endCommandBuffer];
    MTL4CommitOptions *options=[MTL4CommitOptions new];
    [options addFeedbackHandler:^(id<MTL4CommitFeedback> f){
        if (f.error) fprintf(stderr,"commit %s\n",f.error.localizedDescription.UTF8String);
        success=(f.error==nil);
        if (f.GPUStartTime>0 && f.GPUEndTime>f.GPUStartTime)
            micros=1e6*(f.GPUEndTime-f.GPUStartTime);
        dispatch_semaphore_signal(done);
    }];
    [queue commit:&cb count:1 options:options];
    flowCheck(!dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC)),"timeout");
    flowCheck(success && (verify || (isfinite(micros) && micros>0)),"commit or timestamp");
    return micros;
}

// Screen-space reference geometry. A and B get the two endpoints and motion
// fields only. The independently sampled midpoint is for scoring on the CPU.
enum { TP_FULL, TP_HOLES, TP_ANCHOR, TP_HEAD_ONLY, TP_NOMV, TP_SKY, TP_BRIGHT, TP_SINGLE, TP_CUT };
typedef struct {
    const char *name;
    int mode;
    float dx, dy; // foreground displacement from previous to current, in pixels
    int bx, by;   // background displacement, even so its midpoint is exact
    float width;
    int reset;
    int offset, forwardZ; // x shift of the reference, ordinary instead of reverse depth
    int offsetY;
} TPScene;
static const TPScene tpScenes[] = {
    {"empty-pan",    TP_SKY,         0,     0,   48, -16, 0,   0},
    {"empty-still",  TP_SKY,         0,     0,    0,   0, 0,   0},
    {"complete",     TP_FULL,       52,    -8,    0,   0, 8,   0},
    {"complete-sub", TP_FULL,      -43.5f,  6.5f,-8,   0, 4.5f,0},
    {"holes",        TP_HOLES,      48,   -12,    0,   0, 7,   0},
    {"holes-left",   TP_HOLES,     -64,    14,   -8,   4, 5,   0},
    {"pan-holes",    TP_HOLES,      80,   -18,   32,  -8, 9,   0},
    {"anchor",       TP_ANCHOR,     52,    -8,    0,   0, 9,   0},
    {"anchor-sub",   TP_ANCHOR,    -55.5f,  3.5f,-8,   4, 5,   0},
    {"anchor-reset", TP_ANCHOR,     52,    -8,    0,   0, 9,   1},
    {"head-only",    TP_HEAD_ONLY,  52,    -8,    0,   0, 9,   0},
    {"no-vectors",   TP_NOMV,       52,    -8,    0,   0, 9,   0},
    {"still-pole",   TP_FULL,        0,     0,    0,   0, 7,   0},
    {"moving-sky",   TP_FULL,        0,     0,   32,  -8, 7,   0},
    {"co-moving",    TP_FULL,       48,   -12,   48, -12, 7,   0},
    {"holes-z",      TP_HOLES,      48,   -12,    0,   0, 7,   0, 0, 1},
    {"holes-next",   TP_HOLES,      48,   -12,    0,   0, 7,   0, 48, 0, -12},
    {"holes-edge",   TP_HOLES,      48,   -12,    0,   0, 7,   0, 393},
    {"single-end",   TP_SINGLE,     52,    -8,    0,   0, 7,   0},
    {"cut",          TP_CUT,        52,    -8,    0,   0, 7,   0},
    {"bright-pan",   TP_BRIGHT,    -48,    12,   -8,   4, 7,   0},
};
enum { TP_BG, TP_POLE, TP_LAMP, TP_WIRE, TP_AA, TP_TRAIL, TP_ALL, TP_COUNT };
static const char *tpNames[] = {"far", "pole", "lamp", "wire", "aa", "trail", "all"};
typedef struct {
    uint32_t *rgb[3]; // current, reference midpoint, previous
    float *z;
    __fp16 *vel[2];
    unsigned char *region;
} TPFrames;

static inline float tpSat(float x) { return fmaxf(0, fminf(1, x)); }
static inline float tpBox(float x, float y, float a, float b) {
    return tpSat(a + .5f - fabsf(x)) * tpSat(b + .5f - fabsf(y));
}
static inline int tpWave(int x) { return abs((x & 127) - 64); }
static inline bool tpHUD(int x, int y) { return (x >= 5 && x < 90 && y >= 32 && y < 52) || (x >= 1512 && x < 1528 && y >= 448 && y < 472); }

static void tpRender(TPScene s, TPFrames *f) {
    memset(f->region, 0, W * H);
    for (int phase = 0; phase < 3; ++phase) {
        float dt = (1 - phase) * .5f;
        for (int y = 0; y < H; ++y) for (int x = 0; x < W; ++x) {
            int i = y * W + x;
            float u = x + .5f - s.dx * dt - s.offset, v = y + .5f - s.dy * dt - s.offsetY;
            int X = x - (int)(s.bx * dt), Y = y - (int)(s.by * dt);
            int sky = 134 + tpWave(X + 2 * Y) / 3 + tpWave(Y - X / 2) / 4 + tpWave(Y) / 4;
            if (Y > 830) sky = 86 + tpWave(X + Y) / 3;
            if (Y > 420 && Y < 828 && ((X > 180 && X < 186) || (X > 1744 && X < 1750))) sky = 101;

            // A lamp, its post and two oblique wires of different widths.
            float a = 0;
            int kind = TP_BG, ink = 0;
            if (s.mode != TP_SKY && v > 120 && v < 820) {
                float px = u - 1520.25f;
                float pole = tpBox(px, v - 526, s.width * .5f, 271);
                float lamp = fmaxf(tpBox(px - 23, v - 258.4f, 26, 5.5f),
                             fmaxf(tpBox(px - 46, v - 266.4f, 13, 7), tpBox(px - 18, v - 306.4f, 21, 4)));
                if (lamp > 0 || pole > 0) {
                    kind = lamp >= pole ? TP_LAMP : TP_POLE;
                    a = fmaxf(pole, lamp);
                    ink = kind == TP_LAMP ? 38 : 65;
                }
                if (u > 172 && u < 1100) {
                    float h = 226.2f + .311f * (u - 172);
                    float d = fabsf(v - h) * .9549f, d2 = fabsf(v - h - 74) * .9549f;
                    a = fmaxf(tpSat(1.17f - d), tpSat(.95f - d2)) * tpSat(fminf(u - 172, 1100 - u));
                    if (a > 0) { kind = TP_WIRE; ink = 28; }
                }
                if (s.mode == TP_BRIGHT) ink = 242;
            }
            if (s.mode == TP_SINGLE && phase != 0) a = 0;
            if (s.mode == TP_CUT && phase == 2) { a = 0; sky = 0; }
            uint32_t rgba = 0xff000000u;
            for (int k = 0; k < 3; ++k) {
                int c = sky + 9 * k;
                rgba |= (uint32_t)lrintf(c + a * (ink + 3 * k - c)) << (8 * k);
            }
            f->rgb[phase][i] = rgba;

            // Midpoint coverage takes precedence. Endpoint-only pixels form
            // the trail region and are excluded from the clean background.
            if (phase == 1) {
                if (a > 0) f->region[i] = a < .80f ? TP_AA : kind;
                continue;
            }
            if (a > 0 && !f->region[i]) f->region[i] = TP_TRAIL;

            // Vary motion/depth ownership without changing the visible lines.
            bool own = a >= .5f;
            if (s.mode == TP_HOLES && kind != TP_LAMP)
                own &= kind == TP_WIRE ? ((int)u % 13) < 5 : ((int)v % 32) < 10;
            if (s.mode == TP_ANCHOR && kind != TP_LAMP)
                own &= kind == TP_WIRE ? ((int)u % 32) < 3 : fabsf(u - 1520.25f) < .65f;
            if (s.mode == TP_HEAD_ONLY) own &= kind == TP_LAMP;
            if (s.mode == TP_NOMV) own = false;
            int k = phase >> 1;
            if (!k) {
                float depth = own ? .56f : .001f;
                f->z[i] = s.forwardZ ? 1.0f - depth : depth;
            }
            f->vel[k][2*i] = own ? -s.dx : -s.bx;
            f->vel[k][2*i+1] = own ? -s.dy : -s.by;
        }
    }
}

static int tpError(uint32_t p, uint32_t truth) {
    int e = 0;
    for (int k = 0; k < 24; k += 8) {
        int d = abs((int)((p >> k) & 255) - (int)((truth >> k) & 255));
        if (d > e) e = d;
    }
    return e;
}
typedef struct {
    unsigned n, changes, better, worse, big[2], peak[2];
    uint64_t err[2];
} TPMetric;
static void tpAdd(TPMetric *m, bool changed, unsigned a, unsigned b) {
    m->n++;
    m->changes += changed;
    m->better += b < a;
    m->worse += b > a;
    unsigned err[] = {a, b};
    for (int k = 0; k < 2; ++k) {
        m->err[k] += err[k];
        m->big[k] += err[k] >= 24;
        if (err[k] > m->peak[k]) m->peak[k] = err[k];
    }
}
static void header(void) {
    puts("scene,area,n,changes,better,worse,absA,absB,severeA,severeB,peakA,peakB,regressed");
}
static void score(TPScene s, TPFrames *f, const uint32_t *A, const uint32_t *B) {
    TPMetric m[TP_COUNT] = {0};
    unsigned badAlpha = 0, badHUD = 0;
    for (int y = 0; y < H; ++y) for (int x = 0; x < W; ++x) {
        int i = y * W + x;
        badAlpha += (A[i] >> 24) != 255 || (B[i] >> 24) != 255;
        if (tpHUD(x, y)) {
            badHUD += A[i] != 0xff00ff00u || A[i] != B[i];
            continue;
        }
        int a = tpError(A[i], f->rgb[1][i]), b = tpError(B[i], f->rgb[1][i]);
        tpAdd(&m[f->region[i]], A[i] != B[i], a, b);
        tpAdd(&m[TP_ALL], A[i] != B[i], a, b);
    }
    flowCheck(!badAlpha && !badHUD, "alpha or HUD changed");
    flowCheck(m[TP_ALL].n == W * H - 85 * 20 - 16 * 24 && m[TP_BG].n, "missing background");
    if (s.mode != TP_SKY && s.mode != TP_SINGLE) {
        flowCheck(m[TP_POLE].n && m[TP_WIRE].n && m[TP_LAMP].n && m[TP_AA].n, "missing geometry");
        if (s.dx || s.dy) flowCheck(m[TP_TRAIL].n, "missing endpoint silhouettes");
    }
    for (int k = 0; k < TP_COUNT; ++k) {
        TPMetric r = m[k];
        if (!r.n) continue;
        bool loss = r.err[1] > r.err[0] || r.big[1] > r.big[0] || r.peak[1] > r.peak[0];
        printf("%s,%s,%u,%u,%u,%u,%llu,%llu,%u,%u,%u,%u,%d\n", s.name, tpNames[k],
               r.n, r.changes, r.better, r.worse, (unsigned long long)r.err[0], (unsigned long long)r.err[1],
               r.big[0], r.big[1], r.peak[0], r.peak[1], loss);
        if (loss) fprintf(stderr, "%s/%s regressed\n", s.name, tpNames[k]);
        flowCheck(!loss, "region error, severe count or peak increased");
    }
    if (s.mode == TP_SKY || s.mode == TP_SINGLE || s.mode == TP_NOMV || s.mode == TP_BRIGHT ||
        (s.dx == s.bx && s.dy == s.by))
        flowCheck(!m[TP_ALL].changes, "control changed");
    if (!strcmp(s.name,"holes") || !strcmp(s.name,"anchor")) {
        // Reject a disabled switch or a fix that only erases the line.
        flowCheck(m[TP_POLE].big[0] && 2*m[TP_POLE].big[1] < m[TP_POLE].big[0], "pole");
        flowCheck(m[TP_WIRE].big[0] && 2*m[TP_WIRE].big[1] < m[TP_WIRE].big[0], "wire");
        if (s.mode==TP_ANCHOR)
            flowCheck(2*m[TP_TRAIL].big[1] < m[TP_TRAIL].big[0], "endpoint ghosts");
    }
}

static void upload(TPScene s,TPFrames *f){
    MTLRegion box=MTLRegionMake2D(0,0,W,H);
    uint32_t *params=constants.contents;
    params[6]=!s.forwardZ;params[7]=s.reset?2:3;
    [current replaceRegion:box mipmapLevel:0 withBytes:f->rgb[0] bytesPerRow:W*4];
    [previous replaceRegion:box mipmapLevel:0 withBytes:f->rgb[2] bytesPerRow:W*4];
    [ui replaceRegion:box mipmapLevel:0 withBytes:f->rgb[0] bytesPerRow:W*4];
    uint32_t green[85*20];
    for(int i=0;i<85*20;i++)green[i]=0xff00ff00u;
    [ui replaceRegion:MTLRegionMake2D(5,32,85,20) mipmapLevel:0 withBytes:green bytesPerRow:85*4];
    [ui replaceRegion:MTLRegionMake2D(1512,448,16,24) mipmapLevel:0 withBytes:green bytesPerRow:16*4];
    [depth replaceRegion:box mipmapLevel:0 withBytes:f->z bytesPerRow:W*4];
    [mv replaceRegion:box mipmapLevel:0 withBytes:f->vel[0] bytesPerRow:W*4];
    [oldM replaceRegion:box mipmapLevel:0 withBytes:f->vel[!s.reset] bytesPerRow:W*4];
}

// Two fixed crops, columns: switch off, switch on, analytical midpoint.
static void crops(const uint32_t *a, const uint32_t *b, const uint32_t *ref) {
    FILE *file=fopen("thin.ppm","wbx");
    flowCheck(file!=NULL,"cannot create thin.ppm");
    const uint32_t *images[]={a,b,ref};
    fprintf(file,"P6\n384 160\n255\n");
    for(int row=0;row<2;row++) for(int y=0;y<80;y++)
        for(int k=0;k<3;k++) for(int x=0;x<128;x++) {
            int i=(y+(row ? 280 : 510))*W+x+(row ? 410 : 1456);
            fwrite(images[k]+i,1,3,file);
        }
    flowCheck(!ferror(file) && fclose(file)==0,"crop write");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        BOOL verify=argc==2 && !strcmp(argv[1],"verify");
        flowCheck(verify || (argc==2 && !strcmp(argv[1],"timing")), "expected verify or timing");
        setup(verify);
        TPFrames f={0};
        f.z=malloc(W*H*4);
        f.region=malloc(W*H);
        for(int k=0;k<3;k++) f.rgb[k]=malloc(W*H*4);
        for(int k=0;k<2;k++) f.vel[k]=malloc(W*H*4);
        void *base=verify ? malloc(stage.length) : NULL;
        flowCheck(f.region && f.z && f.vel[0] && f.vel[1] && f.rgb[0] && f.rgb[1] && f.rgb[2] && (!verify || base),"allocation");
        if (verify) header();
        else puts("scene,block,order,t0,t1,t2,t3");
        for (unsigned j=0; j<sizeof tpScenes/sizeof tpScenes[0]; j++) @autoreleasepool {
            TPScene s=tpScenes[j];
            tpRender(s,&f);
            upload(s,&f);
            if (verify) {
                run(0,YES);
                memcpy(base,stage.contents,stage.length);
                run(1,YES);
                float cut=((float *)stage.contents)[W*H];
                flowCheck(isfinite(cut) && (cut>.22f)==(s.mode==TP_CUT) && cut==((float *)base)[W*H],"unexpected cut");
                size_t off=W*H*4+256;
                flowCheck(!memcmp((char *)base+off,(char *)stage.contents+off,W*H*8),"projection changed");
                if (s.mode==TP_CUT) {
                    for (int i=0; i<W*H; i++) {
                        uint32_t expected=tpHUD(i%W,i/W) ? 0xff00ff00u : f.rgb[0][i];
                        flowCheck(((uint32_t *)base)[i]==expected && ((uint32_t *)stage.contents)[i]==expected,"cut");
                    }
                    fprintf(stderr,"Cut preserved (score %.3f)\n",cut);
                } else {
                    score(s,&f,base,stage.contents);
                    if (!strcmp(s.name,"anchor")) crops(base,stage.contents,f.rgb[1]);
                }
            } else {
                for(int k=0;k<6;k++) run(k&1,NO);
                for(int block=0;block<20;block++) @autoreleasepool {
                    const char *order=block%5==4 ? "AAAA" : (block%2 ? "BAAB" : "ABBA");
                    printf("%s,%d,%s",s.name,block,order);
                    for(int k=0;k<4;k++) printf(",%.3f",run(order[k]=='B',NO));
                    puts("");
                }
            }
        }
    }
    return 0;
}
