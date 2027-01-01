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
        setenv("SVX_METALFX_FG_CONTACT", b ? "1" : "0", 1);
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

// Road motion is independent of the contact shadow. The stationary vehicle
// occupies the upper side of the depth step. Below it, both frames show
// the same narrow band even when the corresponding old road was hidden.
enum { N=W*H, EDGE=922, NORMAL, INVERT_Z, HUD, RESET, TURN_OFF, PAINT, SINGLE, EMPTY, CUT, DIRT };
typedef struct { const char *name; int dx, dy, mode; } Scene;
static const Scene cases[]={
    {"contact",0,96,NORMAL}, {"diagonal",28,92,NORMAL}, {"fractional",0,95,NORMAL},
    {"forward-z",0,96,INVERT_Z}, {"hud",0,96,HUD}, {"textured",0,96,DIRT},
    {"reset",0,96,RESET}, {"no-shadow",0,96,TURN_OFF}, {"one-end",0,96,SINGLE},
    {"road-mark",0,96,PAINT}, {"static",0,0,NORMAL}, {"pan",96,0,EMPTY}, {"cut",0,96,CUT}
};
static uint32_t gray(unsigned c) { return 0xff000000u | c*0x010101u; }
static bool band(int x, int y) { return abs(x-W/2)<170 && y>=EDGE && y<EDGE+6; }
static bool overlay(Scene s,int x,int y) { return s.mode==HUD && abs(x-W/2)<50 && y>=EDGE-8 && y<EDGE+8; }
static bool body(Scene s,int x,int y) {
    return s.mode!=EMPTY && abs(x-W/2)<194 && y>=720 && y<EDGE;
}
// phase 0 current, 1 analytical midpoint, 2 previous. The midpoint is never bound to Metal.
static uint32_t pixel(Scene s,int x,int y,int phase) {
    if (s.mode==CUT && phase==2) return gray(5);
    if (body(s,x,y)) return gray(y<EDGE-12 ? 172 : 108);
    int X=x+phase*s.dx/2, Y=y+phase*s.dy/2;
    if (s.mode==PAINT && Y>=EDGE && Y<EDGE+6) return gray(24);
    unsigned c=s.mode==DIRT ? 142+((X*13+Y*7)&3) : 144;
    if (band(x,y) && s.mode!=TURN_OFF && s.mode!=PAINT && s.mode!=EMPTY &&
        (s.mode!=SINGLE || phase==0)) c/=6;
    return gray(c);
}
static uint32_t nowPixels[N], oldPixels[N], hudPixels[N];
static float z[N];
static __fp16 motion[2*N];
static void upload(Scene s) {
    uint32_t *params=constants.contents;
    params[6]=s.mode!=INVERT_Z;
    params[7]=s.mode==RESET ? 2 : 3;
    for (int y=0;y<H;y++) for (int x=0;x<W;x++) {
        int i=y*W+x;
        nowPixels[i]=pixel(s,x,y,0);
        oldPixels[i]=pixel(s,x,y,2);
        hudPixels[i]=overlay(s,x,y) ? 0xff00ff00u : nowPixels[i];
        bool car=body(s,x,y);
        float value=car ? .75f : .05f;
        z[i]=params[6] ? value : 1-value;
        motion[2*i]=car ? 0 : -s.dx;
        motion[2*i+1]=car ? 0 : -s.dy;
    }
    MTLRegion rect=MTLRegionMake2D(0,0,W,H);
    [current replaceRegion:rect mipmapLevel:0 withBytes:nowPixels bytesPerRow:W*4];
    [previous replaceRegion:rect mipmapLevel:0 withBytes:oldPixels bytesPerRow:W*4];
    [ui replaceRegion:rect mipmapLevel:0 withBytes:hudPixels bytesPerRow:W*4];
    [depth replaceRegion:rect mipmapLevel:0 withBytes:z bytesPerRow:W*4];
    [mv replaceRegion:rect mipmapLevel:0 withBytes:motion bytesPerRow:W*4];
    [oldM replaceRegion:rect mipmapLevel:0 withBytes:motion bytesPerRow:W*4];
}
static int errorRGB(uint32_t pixel,uint32_t target) {
    int e=0;
    for (int k=0;k<24;k+=8) {
        int d=abs((int)((pixel>>k)&255)-(int)((target>>k)&255));
        if (d>e) e=d;
    }
    return e;
}
static bool score(Scene s,const uint32_t *A,const uint32_t *B) {
    bool positive=s.dy && (s.mode==NORMAL || s.mode==HUD || s.mode==INVERT_Z || s.mode==DIRT);
    int changed=0, extra=0, worse=0, severeA=0, severeB=0, sumA=0, sumB=0;
    for (int y=0;y<H;y++) for (int x=0;x<W;x++) {
        int i=y*W+x;
        if (s.mode==CUT || overlay(s,x,y))
            flowCheck(A[i]==hudPixels[i] && B[i]==hudPixels[i],"cut or HUD");
        if (A[i]!=B[i]) changed++;
        if (!band(x,y) || overlay(s,x,y) || s.mode==CUT) {
            extra+=A[i]!=B[i];
            continue;
        }
        uint32_t target=pixel(s,x,y,1);
        int a=errorRGB(A[i],target), b=errorRGB(B[i],target);
        sumA+=a; sumB+=b;
        worse+=b>a;
        severeA+=a>=24; severeB+=b>=24;
    }
    bool ok=positive ? !extra && !worse && sumB<sumA && severeB<severeA : !changed;
    printf("%s,%d,%d,%d,%d,%d,%d,%d,%d\n",s.name,changed,extra,worse,sumA,sumB,severeA,severeB,ok);
    return ok;
}
int main(int argc,const char **argv) {
    @autoreleasepool {
        BOOL verify=argc==2 && !strcmp(argv[1],"verify");
        flowCheck(verify || (argc==2 && !strcmp(argv[1],"timing")),"expected verify or timing");
        setup(verify);
        void *base=verify ? malloc(stage.length) : NULL;
        flowCheck(!verify || base,"readback");
        bool ok=true;
        puts(verify ? "scene,changed,outside,worse,sumA,sumB,severeA,severeB,pass" : "scene,block,order,t0,t1,t2,t3");
        for (int j=0;j<sizeof(cases)/sizeof(cases[0]);j++) @autoreleasepool {
            Scene s=cases[j];
            upload(s);
            if (verify) {
                run(0,YES); memcpy(base,stage.contents,stage.length);
                run(1,YES);
                float cut=((float *)base)[N];
                flowCheck(isfinite(cut) && (cut>.22f)==(s.mode==CUT) && cut==((float *)stage.contents)[N],"cut score");
                size_t off=N*4+256;
                flowCheck(!memcmp((char *)base+off,(char *)stage.contents+off,N*8),"neighbourhood");
                ok &= score(s,base,stage.contents);
            } else {
                for (int k=0;k<6;k++) run(k&1,NO);
                for (int block=0;block<20;block++) @autoreleasepool {
                    const char *order=block%5==4 ? "AAAA" : (block%2 ? "BAAB" : "ABBA");
                    printf("%s,%d,%s",s.name,block,order);
                    for (int k=0;k<4;k++) printf(",%.3f",run(order[k]=='B',NO));
                    puts("");
                }
            }
        }
        free(base);
        return ok ? 0 : 1;
    }
}
