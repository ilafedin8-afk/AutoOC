#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
static double now(void){return NSProcessInfo.processInfo.systemUptime;}
static NSInteger thermal(void){if(@available(macOS 10.10.3,*))return NSProcessInfo.processInfo.thermalState;return -1;}
static BOOL tooHot(void){return thermal()>=NSProcessInfoThermalStateSerious;}
static NSString *thermalName(NSInteger s){switch(s){case 0:return @"nominal";case 1:return @"fair";case 2:return @"serious";case 3:return @"critical";default:return @"unavailable";}}
static void output(NSDictionary *d){NSData *data=[NSJSONSerialization dataWithJSONObject:d options:NSJSONWritingPrettyPrinted error:nil];fwrite(data.bytes,1,data.length,stdout);fputc('\n',stdout);}
static NSDictionary *cpu(double deadline){
  NSInteger count=MAX(1,MIN(16,NSProcessInfo.processInfo.activeProcessorCount));
  dispatch_group_t group=dispatch_group_create();
  atomic_bool stop=ATOMIC_VAR_INIT(false);atomic_uint_fast64_t ops=ATOMIC_VAR_INIT(0);
  atomic_bool *flag=&stop;atomic_uint_fast64_t *total=&ops;
  for(NSInteger n=0;n<count;n++){
    dispatch_group_async(group,dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
      uint64_t v=(uint64_t)n+1,done=0;
      while(!atomic_load_explicit(flag,memory_order_relaxed)&&now()<deadline){
        for(int i=0;i<16384;i++){v^=v<<13;v^=v>>7;v^=v<<17;done++;}
        __asm__ volatile("" : "+r"(v));
      }
      atomic_fetch_add_explicit(total,done,memory_order_relaxed);
    });
  }
  BOOL hot=NO;while(dispatch_group_wait(group,dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC))!=0){if(tooHot()){hot=YES;atomic_store(flag,true);}if(now()>=deadline)atomic_store(flag,true);}
  return @{@"workers":@(count),@"operations":@(atomic_load(total)),@"status":hot?@"stopped thermally":@"completed"};
}
static NSDictionary *memory(double deadline){
  const size_t count=(64*1024*1024)/sizeof(uint64_t);
  uint64_t *buf=malloc(count*sizeof(uint64_t));if(!buf)return @{@"status":@"allocation failed"};
  uint64_t rounds=0,errors=0;
  while(now()<deadline&&!tooHot()){
    uint64_t pattern=(rounds&1)?0xa55aa55aa55aa55aULL:0x5aa55aa55aa55aa5ULL;
    for(size_t i=0;i<count;i++)buf[i]=pattern^(uint64_t)i;
    volatile uint64_t *check=buf;
    for(size_t i=0;i<count;i++)if(check[i]!=(pattern^(uint64_t)i))errors++;
    rounds++;if(errors)break;
  }
  free(buf);return @{@"memoryMiB":@64,@"verifiedPasses":@(rounds),@"errors":@(errors),@"status":errors?@"failed":tooHot()?@"stopped thermally":@"completed"};
}
static NSDictionary *gpu(double deadline){
  id<MTLDevice> d=MTLCreateSystemDefaultDevice();if(!d)return @{@"status":@"no Metal device"};
  NSString *src=@"#include <metal_stdlib>\nusing namespace metal;\nkernel void stress(device uint *out [[buffer(0)]], uint id [[thread_position_in_grid]]) {uint x=id+1;for(uint i=0;i<256;i++){x^=x<<13;x^=x>>17;x^=x<<5;}out[id]=x;}";
  NSError *err=nil;id<MTLLibrary> lib=[d newLibraryWithSource:src options:nil error:&err];id<MTLFunction> kernel=[lib newFunctionWithName:@"stress"];id<MTLComputePipelineState> pipe=kernel?[d newComputePipelineStateWithFunction:kernel error:&err]:nil;
  id<MTLCommandQueue> queue=[d newCommandQueue];const NSUInteger n=65536;
  id<MTLBuffer> buf=[d newBufferWithLength:n*4 options:MTLResourceStorageModeShared];
  if(!pipe||!queue||!buf)return @{@"status":@"pipeline failed",@"error":err.localizedDescription?:@"unavailable"};
  uint32_t expected=1;for(int i=0;i<256;i++){expected^=expected<<13;expected^=expected>>17;expected^=expected<<5;}
  uint64_t batches=0;NSString *status=@"completed";
  while(now()<deadline&&!tooHot()){
    id<MTLCommandBuffer> cb=[queue commandBuffer];id<MTLComputeCommandEncoder> enc=[cb computeCommandEncoder];if(!enc){status=@"queue failed";break;}
    [enc setComputePipelineState:pipe];[enc setBuffer:buf offset:0 atIndex:0];NSUInteger width=MAX(1,MIN(64,pipe.maxTotalThreadsPerThreadgroup));
    // n=65536 and width chosen to divide n.
    while(n%width)width--;
    [enc dispatchThreadgroups:MTLSizeMake(n/width,1,1) threadsPerThreadgroup:MTLSizeMake(width,1,1)];[enc endEncoding];
    dispatch_semaphore_t sem=dispatch_semaphore_create(0);[cb addCompletedHandler:^(id<MTLCommandBuffer> x){dispatch_semaphore_signal(sem);}];[cb commit];
    if(dispatch_semaphore_wait(sem,dispatch_time(DISPATCH_TIME_NOW,3*NSEC_PER_SEC))!=0){status=@"GPU command timed out";break;}
    uint32_t actual=((volatile uint32_t *)buf.contents)[0];if(cb.status!=MTLCommandBufferStatusCompleted||actual!=expected){status=@"verification failed";break;}batches++;
  }
  if(tooHot())status=@"stopped thermally";
  return @{@"device":d.name?:@"Metal",@"batches":@(batches),@"verifiedThreadsPerBatch":@(n),@"status":status};
}
int main(int argc,char **argv){@autoreleasepool{
  if(argc!=3){fprintf(stderr,"Usage: StressProbe cpu|gpu|memory 5..30\n");return 2;}
  NSString *mode=[NSString stringWithUTF8String:argv[1]];char *end=NULL;long seconds=strtol(argv[2],&end,10);
  if(![@[@"cpu",@"gpu",@"memory"] containsObject:mode]||!end||*end||seconds<5||seconds>30){fprintf(stderr,"Invalid mode or duration\n");return 2;}
  if(tooHot()){output(@{@"status":@"not started: thermal state already serious/critical",@"thermal":thermalName(thermal())});return 1;}
  double start=now(),deadline=start+seconds;NSInteger first=thermal();
  NSDictionary *result=[mode isEqualToString:@"cpu"]?cpu(deadline):[mode isEqualToString:@"memory"]?memory(deadline):gpu(deadline);
  NSMutableDictionary *r=[result mutableCopy];r[@"mode"]=mode;r[@"requestedSeconds"]=@(seconds);r[@"actualSeconds"]=@(now()-start);r[@"thermalBefore"]=thermalName(first);r[@"thermalAfter"]=thermalName(thermal());output(r);return 0;
}}

