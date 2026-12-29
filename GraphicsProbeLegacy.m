#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
int main(int argc,const char *argv[]) {
 @autoreleasepool {
   NSArray<id<MTLDevice>> *devices=MTLCopyAllDevices();
   NSMutableArray *results=[NSMutableArray array];
   NSString *src=@"#include <metal_stdlib>\nusing namespace metal;\nkernel void probe(device uint *out [[buffer(0)]], uint id [[thread_position_in_grid]]) { if (id==0) out[0]=0x504d2026u; }";
   for(id<MTLDevice> d in devices){
     NSError *err=nil;
     id<MTLLibrary> lib=[d newLibraryWithSource:src options:nil error:&err];
     id<MTLFunction> func=[lib newFunctionWithName:@"probe"];
     if(!func){[results addObject:[NSString stringWithFormat:@"%@ — FAIL: %@",d.name,err.localizedDescription?:@"shader unavailable"]];continue;}
     id<MTLComputePipelineState> pipe=[d newComputePipelineStateWithFunction:func error:&err];
     id<MTLCommandQueue> queue=[d newCommandQueue];
     id<MTLBuffer> buf=[d newBufferWithLength:4 options:MTLResourceStorageModeShared];
     id<MTLCommandBuffer> cb=[queue commandBuffer];
     id<MTLComputeCommandEncoder> enc=[cb computeCommandEncoder];
     if(!pipe||!queue||!buf||!cb||!enc){[results addObject:[NSString stringWithFormat:@"%@ — FAIL: %@",d.name,err.localizedDescription?:@"pipeline unavailable"]];continue;}
     uint32_t zero=0;memcpy(buf.contents,&zero,4);
     [enc setComputePipelineState:pipe];[enc setBuffer:buf offset:0 atIndex:0];
     [enc dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)];
     [enc endEncoding];[cb commit];[cb waitUntilCompleted];
     uint32_t value=0;memcpy(&value,buf.contents,4);
     BOOL pass=cb.status==MTLCommandBufferStatusCompleted && value==0x504d2026u;
     [results addObject:[NSString stringWithFormat:@"%@ — Metal compute %@",d.name,pass?@"PASS":@"FAIL"]];
   }
   if(!results.count)[results addObject:@"Metal: no devices"];
   NSData *data=[NSJSONSerialization dataWithJSONObject:results options:0 error:nil];
   fwrite(data.bytes,1,data.length,stdout);fputc('\n',stdout);
 }
 return 0;
}

