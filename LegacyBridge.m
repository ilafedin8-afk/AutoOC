#import "LegacyBridge.h"
#import <WebKit/WebKit.h>
#import <Metal/Metal.h>
#import <OpenCL/OpenCL.h>
#import <CommonCrypto/CommonDigest.h>
#include <sys/sysctl.h>

static NSString *Str(id o){return [o isKindOfClass:NSString.class]?o:@"";}
static NSDictionary *Dict(id o){return [o isKindOfClass:NSDictionary.class]?o:@{};}
static NSArray *Arr(id o){return [o isKindOfClass:NSArray.class]?o:@[];}
static NSString *Canonical(NSString *p){if(![p hasPrefix:@"/"])return nil;return [[[p stringByStandardizingPath] stringByResolvingSymlinksInPath] stringByStandardizingPath];}
static BOOL Within(NSString *path,NSString *root){return [path isEqualToString:root]||[path hasPrefix:[root stringByAppendingString:@"/"]];}
static BOOL ArmHost(void){int value=0;size_t len=sizeof(value);return sysctlbyname("hw.optional.arm64",&value,&len,NULL,0)==0&&value!=0;}
static NSString *Downloads(void){return [NSSearchPathForDirectoriesInDomains(NSDownloadsDirectory,NSUserDomainMask,YES) firstObject]?:[NSHomeDirectory() stringByAppendingPathComponent:@"Downloads"];}
static NSString *ErrorText(NSError *e,NSString *fallback){return e.localizedDescription?:fallback;}
static id PlistJSON(id object) {
    if([object isKindOfClass:NSDictionary.class]){NSMutableDictionary *r=[NSMutableDictionary dictionary];for(NSString *key in object)r[key]=PlistJSON(object[key]);return r;}
    if([object isKindOfClass:NSArray.class]){NSMutableArray *r=[NSMutableArray array];for(id value in object)[r addObject:PlistJSON(value)];return r;}
    if([object isKindOfClass:NSData.class])return [object base64EncodedStringWithOptions:0];
    if([object isKindOfClass:NSDate.class])return [object description];
    return object?:NSNull.null;
}
static NSDictionary *RunTask(NSString *exe,NSArray *args,NSTimeInterval timeout,BOOL python) {
    NSTask *task=[NSTask new];task.launchPath=exe;task.arguments=args;
    NSPipe *pipe=[NSPipe pipe];task.standardOutput=pipe;task.standardError=pipe;
    if(python){NSMutableDictionary *env=[NSProcessInfo.processInfo.environment mutableCopy];
        [env removeObjectForKey:@"PYTHONPATH"];[env removeObjectForKey:@"PYTHONHOME"];env[@"PYTHONNOUSERSITE"]=@"1";task.environment=env;}
    @try {
        [task launch];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(timeout*NSEC_PER_SEC)),dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{if(task.running)[task terminate];});
        NSData *bytes=[[pipe fileHandleForReading] readDataToEndOfFile];[task waitUntilExit];
        return @{@"status":@(task.terminationStatus),@"data":bytes?:[NSData data],@"text":[[NSString alloc]initWithData:bytes encoding:NSUTF8StringEncoding]?:@""};
    }@catch(NSException *ex){return @{@"status":@(-1),@"data":[NSData data],@"text":ex.reason?:@"Unable to launch process"};}
}
static NSString *Python(void) {
    NSMutableArray *candidates=[NSMutableArray arrayWithArray:@[@"/opt/homebrew/bin/python3",@"/usr/local/bin/python3",@"/opt/local/bin/python3"]];
    NSString *framework=@"/Library/Frameworks/Python.framework/Versions";
    NSArray *versions=[[NSFileManager.defaultManager contentsOfDirectoryAtPath:framework error:nil] sortedArrayUsingComparator:^NSComparisonResult(NSString *a,NSString *b){return [b compare:a options:NSNumericSearch];}];
    for(NSString *v in versions)if(![v isEqualToString:@"Current"])[candidates addObject:[NSString stringWithFormat:@"%@/%@/bin/python3",framework,v]];
    if([NSFileManager.defaultManager fileExistsAtPath:@"/Library/Developer/CommandLineTools/usr/bin/python3"]||
       [NSFileManager.defaultManager fileExistsAtPath:@"/Applications/Xcode.app/Contents/Developer/usr/bin/python3"])[candidates addObject:@"/usr/bin/python3"];
    for(NSString *p in candidates)if([NSFileManager.defaultManager isExecutableFileAtPath:p]){
        NSDictionary *r=RunTask(p,@[@"-I",@"-c",@"import sys; sys.exit(0 if sys.version_info >= (3,9) else 1)"],8,YES);if([r[@"status"] integerValue]==0)return p;
    }
    return nil;
}
static NSArray *Graphics(void){
    NSMutableArray *out=[NSMutableArray array];NSArray<id<MTLDevice>> *devices=MTLCopyAllDevices();
    for(id<MTLDevice> device in devices){
        NSError *err=nil;NSString *src=@"#include <metal_stdlib>\nusing namespace metal; kernel void probe(device uint *out [[buffer(0)]], uint id [[thread_position_in_grid]]) { if(id==0) out[0]=0x504d2026u; }";
        id<MTLLibrary> lib=[device newLibraryWithSource:src options:nil error:&err];id<MTLFunction> f=[lib newFunctionWithName:@"probe"];
        id<MTLComputePipelineState> pipeline=f?[device newComputePipelineStateWithFunction:f error:&err]:nil;
        id<MTLBuffer> buffer=[device newBufferWithLength:4 options:MTLResourceStorageModeShared];id<MTLCommandQueue> queue=[device newCommandQueue];
        id<MTLCommandBuffer> cb=[queue commandBuffer];id<MTLComputeCommandEncoder> encoder=[cb computeCommandEncoder];
        BOOL success=NO;if(pipeline&&buffer&&encoder){
            *(uint32_t*)buffer.contents=0;[encoder setComputePipelineState:pipeline];[encoder setBuffer:buffer offset:0 atIndex:0];
            [encoder dispatchThreadgroups:MTLSizeMake(1,1,1) threadsPerThreadgroup:MTLSizeMake(1,1,1)];[encoder endEncoding];[cb commit];[cb waitUntilCompleted];
            success=cb.status==MTLCommandBufferStatusCompleted&&*(uint32_t*)buffer.contents==0x504d2026u;
        }
        [out addObject:[NSString stringWithFormat:@"Metal: %@ — %@",device.name,success?@"PASS":(err.localizedDescription?:cb.error.localizedDescription?:@"FAIL")]];
    }if(devices.count==0)[out addObject:@"Metal: no devices"];
    cl_uint n=0;if(clGetPlatformIDs(0,NULL,&n)==CL_SUCCESS&&n>0&&n<256){
        cl_platform_id platforms[256];if(clGetPlatformIDs(n,platforms,NULL)==CL_SUCCESS){
            BOOL found=NO;for(cl_uint i=0;i<n;i++){cl_uint count=0;if(clGetDeviceIDs(platforms[i],CL_DEVICE_TYPE_GPU,0,NULL,&count)!=CL_SUCCESS||count==0||count>256)continue;
                cl_device_id ids[256];if(clGetDeviceIDs(platforms[i],CL_DEVICE_TYPE_GPU,count,ids,NULL)!=CL_SUCCESS)continue;
                for(cl_uint j=0;j<count;j++){char name[1024]={0};if(clGetDeviceInfo(ids[j],CL_DEVICE_NAME,sizeof(name)-1,name,NULL)==CL_SUCCESS){[out addObject:[NSString stringWithFormat:@"OpenCL GPU: %s",name]];found=YES;}}
            }if(!found)[out addObject:@"OpenCL: no GPU"];
        }
    }else [out addObject:@"OpenCL: no platforms"];
    BOOL vk=NO;for(NSString *p in @[@"/usr/local/lib/libvulkan.1.dylib",@"/opt/homebrew/lib/libvulkan.1.dylib",@"/Library/Frameworks/MoltenVK.framework"]){if([NSFileManager.defaultManager fileExistsAtPath:p]){[out addObject:[@"Vulkan: loader found (not tested): " stringByAppendingString:p]];vk=YES;break;}}
    if(!vk)[out addObject:@"Vulkan: loader not detected"];[out addObject:@"DirectX: not native on macOS"];return out;
}
static NSSet *OfficialRepos(void){
    return [NSSet setWithArray:@[@"acidanthera/OpenCorePkg",@"acidanthera/Lilu",@"acidanthera/VirtualSMC",@"acidanthera/WhateverGreen",@"acidanthera/AppleALC",@"acidanthera/IntelMausi",@"acidanthera/BrcmPatchRAM",@"acidanthera/NVMeFix",@"acidanthera/RestrictEvents",@"acidanthera/FeatureUnlock",@"acidanthera/CpuTscSync",@"averycblack/ECEnabler",@"acidanthera/CPUFriend",@"acidanthera/BrightnessKeys",@"acidanthera/AirportBrcmFixup",@"acidanthera/HibernationFixup",@"acidanthera/VoodooPS2",@"acidanthera/gfxutil",@"acidanthera/MaciASL",@"acidanthera/AppleALCU",@"OpenIntelWireless/itlwm",@"OpenIntelWireless/IntelBluetoothFirmware",@"OpenIntelWireless/HeliPort",@"USBToolBox/kext",@"USBToolBox/tool",@"benbaker76/Hackintool",@"crystalidea/macs-fan-control",@"ic005k/OCAuxiliaryTools",@"dortania/OpenCore-Legacy-Patcher",@"Mieze/RTL8111_driver_for_OS_X",@"Mieze/LucyRTL8125Ethernet",@"Mieze/RTL812xLucy",@"corpix/IntelMausiEthernet",@"VoodooI2C/VoodooI2C",@"VoodooI2C/VoodooI2CHID",@"corpnewt/ProperTree",@"corpnewt/GenSMBIOS",@"corpnewt/SSDTTime",@"0xFireWolf/RealtekCardReader",@"0xFireWolf/RealtekCardReaderFriend"]];
}
static BOOL OfficialURL(NSURL *url){
    if(![url.scheme.lowercaseString isEqualToString:@"https"]||url.user||url.password||url.port)return NO;
    NSString *host=url.host.lowercaseString,*path=url.path;
    if([host isEqualToString:@"github.com"]){
        if([@[@"/acidanthera",@"/OpenIntelWireless"] containsObject:path])return YES;
        for(NSString *repo in OfficialRepos())if(Within(path,[NSString stringWithFormat:@"/%@",repo]))return YES;
        return NO;
    }
    return [@[@"dortania.github.io",@"crystalidea.com",@"www.crystalidea.com",@"blackmagicdesign.com",@"www.blackmagicdesign.com",@"apps.apple.com",@"support.apple.com",@"openintelwireless.github.io",@"python.org",@"www.python.org",@"developer.apple.com",@"www.apple.com",@"apple.com"] containsObject:host];
}

@interface AutoOCWeakHandler:NSObject<WKScriptMessageHandler>
@property(nonatomic,weak) id<WKScriptMessageHandler> delegate;
@end
@implementation AutoOCWeakHandler
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m{[self.delegate userContentController:c didReceiveScriptMessage:m];}
@end

@interface LegacyBridgeController () <WKScriptMessageHandler, WKNavigationDelegate>
@property(nonatomic,strong) WKWebView *webView;
@property(nonatomic,copy) NSString *localRoot;
@property(nonatomic,strong) NSMutableSet<NSString*> *selectedFiles;
@property(nonatomic,strong) NSMutableSet<NSString*> *selectedDirs;
@property(nonatomic,strong) NSMutableSet<NSString*> *originalConfigs;
@property(nonatomic,strong) NSMutableDictionary<NSString*,NSDictionary*> *assets;
@end

@implementation LegacyBridgeController
- (instancetype)init {self=[super initWithNibName:nil bundle:nil];if(self){
    _selectedFiles=[NSMutableSet set];_selectedDirs=[NSMutableSet set];_originalConfigs=[NSMutableSet set];_assets=[NSMutableDictionary dictionary];
}return self;}
- (void)loadView {
    self.localRoot=Canonical(NSBundle.mainBundle.resourcePath);
    WKWebViewConfiguration *config=[WKWebViewConfiguration new];config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    AutoOCWeakHandler *handler=[AutoOCWeakHandler new];handler.delegate=self;[config.userContentController addScriptMessageHandler:handler name:@"autooc"];
    self.webView=[[WKWebView alloc]initWithFrame:NSMakeRect(0,0,1000,700) configuration:config];self.webView.navigationDelegate=self;self.view=self.webView;
    NSURL *index=[NSBundle.mainBundle URLForResource:@"index" withExtension:@"html"];
    if(!index)index=[NSBundle.mainBundle URLForResource:@"index" withExtension:@"html" subdirectory:@"web"];
    if(index)[self.webView loadFileURL:index allowingReadAccessToURL:index.URLByDeletingLastPathComponent];
    else [self.webView loadHTMLString:@"<h1>AutoOC</h1><p>Bundled UI missing.</p>" baseURL:nil];
}
- (void)webView:(WKWebView*)w decidePolicyForNavigationAction:(WKNavigationAction*)action decisionHandler:(void(^)(WKNavigationActionPolicy))handler {
    NSURL *url=action.request.URL;NSString *path=Canonical(url.path);
    BOOL allow=url.isFileURL&&path&&Within(path,self.localRoot);
    handler(allow?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (void)reply:(id)ident result:(id)result error:(NSString*)error {
    dispatch_async(dispatch_get_main_queue(),^{
        NSArray *payload=@[ident?:NSNull.null,result?:NSNull.null,error?:NSNull.null];
        NSData *json=[NSJSONSerialization dataWithJSONObject:payload options:0 error:nil];if(!json)return;
        NSString *s=[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding];
        s=[[s stringByReplacingOccurrencesOfString:@"\u2028" withString:@"\\u2028"]stringByReplacingOccurrencesOfString:@"\u2029" withString:@"\\u2029"];
        [self.webView evaluateJavaScript:[NSString stringWithFormat:@"window.autoocResponse && window.autoocResponse.apply(null,%@);",s] completionHandler:nil];
    });
}
- (BOOL)granted:(NSString*)p {NSString *path=Canonical(p);if(!path)return NO;if([self.selectedFiles containsObject:path])return YES;for(NSString *d in self.selectedDirs)if(Within(path,d))return YES;return NO;}
- (void)grant:(NSString*)p directory:(BOOL)isDirectory {NSString *q=Canonical(p);if(q)[isDirectory?self.selectedDirs:self.selectedFiles addObject:q];}
- (void)choose:(id)ident args:(NSDictionary*)a {
    NSString *kind=Str(a[@"kind"]);NSOpenPanel *p=NSOpenPanel.openPanel;
    p.canChooseDirectories=[kind isEqualToString:@"directory"];p.canChooseFiles=!p.canChooseDirectories;
    p.allowsMultipleSelection=[a[@"multiple"] boolValue];p.treatsFilePackagesAsDirectories=NO;
    if([kind isEqualToString:@"kext"])p.allowedFileTypes=@[@"kext"];
    else if([kind isEqualToString:@"aml"])p.allowedFileTypes=@[@"aml"];
    else if([kind isEqualToString:@"config"])p.allowedFileTypes=@[@"plist"];
    else if(![@[@"file",@"directory"] containsObject:kind]){[self reply:ident result:nil error:@"Unsupported chooser"];return;}
    if([p runModal]!=NSModalResponseOK){[self reply:ident result:@[] error:nil];return;}
    NSMutableArray *paths=[NSMutableArray array];for(NSURL *url in p.URLs){[self grant:url.path directory:p.canChooseDirectories];[paths addObject:url.path];}
    [self reply:ident result:paths error:nil];
}
- (void)run:(id)ident args:(NSDictionary*)a {
    NSString *backend=Str(a[@"backend"]);NSArray *input=Arr(a[@"arguments"]);NSMutableArray *args=[input mutableCopy];
    if(!args.count||args.count>250){[self reply:ident result:nil error:@"Invalid backend arguments"];return;}
    for(id value in args)if(![value isKindOfClass:NSString.class]||[value length]>32768){[self reply:ident result:nil error:@"Invalid argument"];return;}
    NSString *operation=args[0],*script=nil;
    if([backend isEqualToString:@"hardware"]){
        if(args.count!=1||![@[@"pci",@"acpi",@"usb",@"all"]containsObject:operation]){[self reply:ident result:nil error:@"Invalid hardware operation"];return;}
        script=@"hardware_v6";
    }else if([backend isEqualToString:@"core"]){
        if(![@[@"preview",@"build",@"hardware",@"download"] containsObject:operation]){[self reply:ident result:nil error:@"Unsupported core operation"];return;}
        if([operation isEqualToString:@"hardware"]&&ArmHost()){[self reply:ident result:nil error:@"Apple Silicon: x86 kext recommendations disabled. Use native hardware scan."];return;}
        NSSet *paths=[NSSet setWithArray:@[@"--efi",@"--out",@"--kext",@"--aml",@"--catalog"]];
        NSSet *values=[NSSet setWithArray:@[@"--path",@"--key",@"--type",@"--value",@"--tool"]];
        BOOL hasOut=NO,hasEFI=NO;
        for(NSUInteger i=1;i<args.count;i+=2){
            if(i+1>=args.count){[self reply:ident result:nil error:@"Missing argument value"];return;}
            NSString *key=args[i],*value=args[i+1];
            if([key isEqualToString:@"--out"])hasOut=YES;if([key isEqualToString:@"--efi"])hasEFI=YES;
            if([paths containsObject:key]){
                if(value.length&&![self granted:value]){
                    BOOL ownDownload=[key isEqualToString:@"--out"]&&[operation isEqualToString:@"download"]&&[Canonical(value) isEqualToString:Canonical(Downloads())];
                    if(!ownDownload){[self reply:ident result:nil error:@"Select the path using the file chooser first."];return;}
                }
            }else if(![values containsObject:key]){[self reply:ident result:nil error:@"Invalid flag"];return;}
        }
        if([operation isEqualToString:@"download"]&&!hasOut){[args addObjectsFromArray:@[@"--out",Downloads()]];}
        if(([@[@"preview",@"build"]containsObject:operation]&&!hasEFI)||([operation isEqualToString:@"build"]&&!hasOut)){[self reply:ident result:nil error:@"Choose source EFI and output folder."];return;}
        if([operation isEqualToString:@"build"]){NSAlert *question=[NSAlert new];question.messageText=@"Create a new EFI copy?";question.informativeText=@"The selected source EFI is kept intact. Output is written into a new folder.";[question addButtonWithTitle:@"Create copy"];[question addButtonWithTitle:@"Cancel"];if([question runModal]!=NSAlertFirstButtonReturn){[self reply:ident result:nil error:@"Cancelled"];return;}}
        script=@"autooc_core";
    }else{[self reply:ident result:nil error:@"Unknown backend"];return;}
    NSString *path=[NSBundle.mainBundle pathForResource:script ofType:@"py"];
    if(!path){[self reply:ident result:nil error:@"Bundled backend not found"];return;}
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSString *python=Python();if(!python){[self reply:ident result:nil error:@"Python 3.9+ required. Install a compatible Python from python.org or Command Line Tools; no automatic installation was performed."];return;}
        NSMutableArray *cli=[NSMutableArray arrayWithArray:@[@"-I",path]];[cli addObjectsFromArray:args];
        NSDictionary *result=RunTask(python,cli,[operation isEqualToString:@"download"]?1800:180,YES);
        if([result[@"status"] integerValue]!=0){[self reply:ident result:nil error:result[@"text"]];return;}
        id json=[NSJSONSerialization JSONObjectWithData:result[@"data"] options:0 error:nil];
        id response=json?:result[@"text"];
        dispatch_async(dispatch_get_main_queue(),^{
            NSDictionary *r=Dict(response);
            if(Str(r[@"output"]).length)[self grant:Str(r[@"output"]) directory:YES];
            if(Str(r[@"downloaded"]).length)[self grant:Str(r[@"downloaded"]) directory:NO];
            [self reply:ident result:response error:nil];
        });
    });
}
- (void)exportReport:(id)ident args:(NSDictionary*)a {
    NSString *format=Str(a[@"format"]).lowercaseString,*text=Str(a[@"text"]);
    if(![@[@"txt",@"md",@"rtf"]containsObject:format]||text.length>4000000){[self reply:ident result:nil error:@"Invalid export"];return;}
    NSSavePanel *panel=NSSavePanel.savePanel;panel.allowedFileTypes=@[format];NSString *name=Str(a[@"defaultName"]).lastPathComponent;panel.nameFieldStringValue=name.length?name:[@"AutoOC-report" stringByAppendingPathExtension:format];
    if([panel runModal]!=NSModalResponseOK){[self reply:ident result:nil error:@"Cancelled"];return;}
    NSData *data=nil;NSError *e=nil;
    if([format isEqualToString:@"rtf"]){NSAttributedString *at=[[NSAttributedString alloc]initWithString:text attributes:@{NSFontAttributeName:[NSFont userFixedPitchFontOfSize:13]?:[NSFont systemFontOfSize:13]}];data=[at RTFFromRange:NSMakeRange(0,at.length) documentAttributes:@{NSDocumentTypeDocumentAttribute:NSRTFTextDocumentType}];}
    else data=[text dataUsingEncoding:NSUTF8StringEncoding];
    BOOL ok=[data writeToURL:panel.URL options:NSDataWritingAtomic error:&e];if(ok)[self grant:panel.URL.path directory:NO];[self reply:ident result:ok?panel.URL.path:nil error:ok?nil:ErrorText(e,@"Could not save report")];
}
- (void)plistRead:(id)ident args:(NSDictionary*)a {
    NSString *path=Canonical(Str(a[@"path"]));if(!path||![self granted:path]||![path.pathExtension.lowercaseString isEqualToString:@"plist"]){[self reply:ident result:nil error:@"Choose config.plist first"];return;}
    NSError *err=nil;NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:path error:&err];
    if(!attributes||[attributes[NSFileSize] unsignedLongLongValue]>10000000){[self reply:ident result:nil error:@"Invalid plist file"];return;}
    NSData *bytes=[NSData dataWithContentsOfFile:path options:0 error:&err];NSPropertyListFormat fmt;
    id plist=bytes?[NSPropertyListSerialization propertyListWithData:bytes options:NSPropertyListImmutable format:&fmt error:&err]:nil;
    NSData *xml=plist?[NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:&err]:nil;
    if(xml){[self.originalConfigs addObject:path];[self reply:ident result:[[NSString alloc]initWithData:xml encoding:NSUTF8StringEncoding] error:nil];}
    else [self reply:ident result:nil error:ErrorText(err,@"Invalid plist")];
}
- (void)plistCopy:(id)ident args:(NSDictionary*)a{
    NSString *xml=Str(a[@"xml"]);if(xml.length>10000000){[self reply:ident result:nil error:@"Plist too large"];return;}
    NSError *err=nil;id plist=[NSPropertyListSerialization propertyListWithData:[xml dataUsingEncoding:NSUTF8StringEncoding] options:NSPropertyListImmutable format:NULL error:&err];
    if(![plist isKindOfClass:NSDictionary.class]){[self reply:ident result:nil error:ErrorText(err,@"Invalid plist dictionary")];return;}
    NSData *data=[NSPropertyListSerialization dataWithPropertyList:plist format:NSPropertyListXMLFormat_v1_0 options:0 error:&err];
    if(!data){[self reply:ident result:nil error:ErrorText(err,@"Could not serialize plist")];return;}
    NSSavePanel *p=NSSavePanel.savePanel;p.allowedFileTypes=@[@"plist"];NSString *name=Str(a[@"defaultName"]).lastPathComponent;p.nameFieldStringValue=name.length?name:@"config-copy.plist";
    if([p runModal]!=NSModalResponseOK){[self reply:ident result:nil error:@"Cancelled"];return;}
    if([self.originalConfigs containsObject:Canonical(p.URL.path)]){[self reply:ident result:nil error:@"Select a different file; the original config is preserved."];return;}
    BOOL ok=[data writeToURL:p.URL options:NSDataWritingAtomic error:&err];if(ok)[self grant:p.URL.path directory:NO];
    [self reply:ident result:ok?p.URL.path:nil error:ok?nil:ErrorText(err,@"Could not save plist copy")];
}
- (void)disks:(id)ident {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSArray *keys=@[NSURLVolumeNameKey,NSURLVolumeLocalizedFormatDescriptionKey,NSURLVolumeIsReadOnlyKey];NSMutableArray *volumes=[NSMutableArray array];
        for(NSURL *u in [NSFileManager.defaultManager mountedVolumeURLsIncludingResourceValuesForKeys:keys options:0]){
            NSDictionary *v=[u resourceValuesForKeys:keys error:nil]?:@{};NSString *path=u.path;
            NSDictionary *row=@{@"path":path?:@"",@"name":v[NSURLVolumeNameKey]?:u.lastPathComponent,@"format":v[NSURLVolumeLocalizedFormatDescriptionKey]?:@"",@"readOnly":v[NSURLVolumeIsReadOnlyKey]?:@NO,@"efi":@([NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"EFI/OC/config.plist"]])};
            [volumes addObject:row];
        }
        NSDictionary *r=RunTask(@"/usr/sbin/diskutil",@[@"list",@"-plist"],30,NO);id plist=[NSPropertyListSerialization propertyListWithData:r[@"data"] options:NSPropertyListImmutable format:NULL error:nil];
        [self reply:ident result:@{@"volumes":volumes,@"diskutil":PlistJSON(plist),@"downloads":Downloads(),@"home":NSHomeDirectory()} error:nil];
    });
}
- (void)sleepDiagnostics:(id)ident {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSDictionary *assertions=RunTask(@"/usr/bin/pmset",@[@"-g",@"assertions"],10,NO);
        NSDictionary *settings=RunTask(@"/usr/bin/pmset",@[@"-g",@"custom"],10,NO);
        NSDictionary *logs=RunTask(@"/usr/bin/pmset",@[@"-g",@"log"],30,NO);
        NSMutableArray *recent=[NSMutableArray array];
        NSArray *all=[Str(logs[@"text"]) componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet];
        for(NSString *line in [all reverseObjectEnumerator]){
            if(recent.count>=50)break;
            if([line rangeOfString:@"Wake reason" options:NSCaseInsensitiveSearch].location!=NSNotFound||
               [line rangeOfString:@"Wake from" options:NSCaseInsensitiveSearch].location!=NSNotFound||
               [line rangeOfString:@"Entering Sleep" options:NSCaseInsensitiveSearch].location!=NSNotFound||
               [line rangeOfString:@"Sleep failure" options:NSCaseInsensitiveSearch].location!=NSNotFound||
               [line rangeOfString:@"DarkWake" options:NSCaseInsensitiveSearch].location!=NSNotFound){[recent addObject:line];}
        }
        NSString *summary=[[[recent reverseObjectEnumerator]allObjects] componentsJoinedByString:@"\n"];
        NSMutableArray *recs=[NSMutableArray array],*errors=[NSMutableArray array];
        if([summary rangeOfString:@"XHC" options:NSCaseInsensitiveSearch].location!=NSNotFound||
           [summary rangeOfString:@"USB" options:NSCaseInsensitiveSearch].location!=NSNotFound){
            [recs addObject:@"USB / XHC appears in recent wake events. Check the target computer's USB map, external devices and wake-capable ports; do not reuse another computer's map."];
        }
        if([summary rangeOfString:@"Bluetooth" options:NSCaseInsensitiveSearch].location!=NSNotFound||
           [summary rangeOfString:@"BT " options:NSCaseInsensitiveSearch].location!=NSNotFound){
            [recs addObject:@"Bluetooth appears in recent wake events. Check peripheral wake behavior and try a controlled sleep test with peripherals disconnected."];
        }
        if([summary rangeOfString:@"Network" options:NSCaseInsensitiveSearch].location!=NSNotFound||
           [summary rangeOfString:@"LAN" options:NSCaseInsensitiveSearch].location!=NSNotFound){
            [recs addObject:@"Network appears in recent wake events. Check Wake-on-LAN and active network clients; do not change firmware or power settings blindly."];
        }
        if([Str(assertions[@"text"]) rangeOfString:@"PreventSystemSleep" options:NSCaseInsensitiveSearch].location!=NSNotFound){
            [recs addObject:@"Inspect nonzero PreventSystemSleep and PreventUserIdleSystemSleep assertions and the owning processes. Close ordinary applications only after saving work."];
        }
        if(!recent.count)[recs addObject:@"No recent wake/sleep reason was found. Manually reproduce sleep once, then rerun the report."];
        if(ArmHost())[recs addObject:@"Apple Silicon: Intel OpenCore sleep patches do not apply."];
        else [recs addObject:@"For a Hackintosh, compare the machine-specific ACPI, USB mapping and exact OpenCore version; no SSDT or EFI changes are applied."];
        if([assertions[@"status"]integerValue]!=0)[errors addObject:@"pmset assertions unavailable"];
        if([settings[@"status"]integerValue]!=0)[errors addObject:@"pmset settings unavailable"];
        if([logs[@"status"]integerValue]!=0)[errors addObject:@"pmset log unavailable"];
        [self reply:ident result:@{@"assertions":Str(assertions[@"text"]),@"settings":Str(settings[@"text"]),@"recent":summary,@"recommendations":recs,@"errors":errors} error:nil];
    });
}
- (void)sleepFix:(id)ident args:(NSDictionary*)a {
    if(ArmHost()){[self reply:ident result:nil error:@"Apple Silicon: Intel Hackintosh sleep corrections do not apply."];return;}
    NSSet *allowed=[NSSet setWithArray:@[@"hibernatemode",@"standby",@"autopoweroff",@"womp",@"powernap"]];
    NSArray *selection=Arr(a[@"settings"]);NSMutableOrderedSet *keys=[NSMutableOrderedSet orderedSet];
    for(id key in selection){if(![key isKindOfClass:NSString.class]||![allowed containsObject:key]){[self reply:ident result:nil error:@"Unknown or unsupported sleep setting"];return;}[keys addObject:key];}
    if(!keys.count){[self reply:ident result:nil error:@"Select targeted sleep settings after reviewing the sleep report."];return;}
    NSAlert *notice=[NSAlert new];notice.messageText=@"Prepare reversible sleep changes?";
    notice.informativeText=@"These optional Intel-only workarounds affect macOS power management, not EFI. Disabling hibernation/deep sleep can drain the battery and lose unsaved work on power loss. Disabling Wake-on-LAN or Power Nap can prevent network wake or background updates. Scripts will be generated only; nothing is changed now.";
    [notice addButtonWithTitle:@"Prepare scripts"];[notice addButtonWithTitle:@"Cancel"];
    if([notice runModal]!=NSAlertFirstButtonReturn){[self reply:ident result:nil error:@"Cancelled"];return;}
    NSOpenPanel *panel=NSOpenPanel.openPanel;panel.canChooseDirectories=YES;panel.canChooseFiles=NO;
    if([panel runModal]!=NSModalResponseOK){[self reply:ident result:nil error:@"Cancelled"];return;}
    NSString *parent=panel.URL.path;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{
        NSDictionary *raw=RunTask(@"/usr/bin/pmset",@[@"-g",@"custom"],10,NO);
        if([raw[@"status"]integerValue]!=0){[self reply:ident result:nil error:@"Could not read original pmset values; nothing written."];return;}
        NSMutableDictionary *profiles=[NSMutableDictionary dictionary];
        NSString *profile=nil;NSRegularExpression *setting=[NSRegularExpression regularExpressionWithPattern:@"^\\s*([A-Za-z0-9_]+)\\s+([0-9]+)\\s*$" options:0 error:nil];
        for(NSString *line in [Str(raw[@"text"]) componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]){
            NSString *trim=[line stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
            if([trim isEqualToString:@"Battery Power:"])profile=@"-b";else if([trim isEqualToString:@"AC Power:"])profile=@"-c";else if([trim isEqualToString:@"UPS Power:"])profile=@"-u";
            else if(profile){
                NSTextCheckingResult *match=[setting firstMatchInString:line options:0 range:NSMakeRange(0,line.length)];
                if(match.numberOfRanges==3){NSString *k=[line substringWithRange:[match rangeAtIndex:1]],*v=[line substringWithRange:[match rangeAtIndex:2]];
                    if([allowed containsObject:k]){if(!profiles[profile])profiles[profile]=[NSMutableDictionary dictionary];profiles[profile][k]=v;}
                }
            }
        }
        NSMutableArray *apply=[NSMutableArray array],*rollback=[NSMutableArray array],*changes=[NSMutableArray array],*warnings=[NSMutableArray array];
        for(NSString *flag in @[@"-b",@"-c",@"-u"])for(NSString *key in keys){
            NSString *old=profiles[flag][key];
            if(!old.length||[old isEqualToString:@"0"])continue;
            [changes addObject:[NSString stringWithFormat:@"%@ %@: %@ → 0",flag,key,old]];
            [apply addObject:[NSString stringWithFormat:@"/usr/bin/sudo /usr/bin/pmset %@ %@ 0",flag,key]];
            [rollback addObject:[NSString stringWithFormat:@"/usr/bin/sudo /usr/bin/pmset %@ %@ %@",flag,key,old]];
        }
        if(!changes.count){[self reply:ident result:@{@"changes":@[],@"warnings":@[@"Selected settings are already zero or not supported by this machine. Nothing written."]} error:nil];return;}
        [warnings addObject:@"Reversible power-setting workaround, not a universal sleep repair. Verify sleep and battery behavior after applying."];
        [warnings addObject:@"Do not apply these Intel workarounds on Apple Silicon. Scripts require manual confirmation and administrator authentication."];
        if([keys containsObject:@"hibernatemode"]||[keys containsObject:@"standby"]||[keys containsObject:@"autopoweroff"])[warnings addObject:@"Deep sleep/hibernation disabled: increased battery drain and risk of losing unsaved work if power is lost."];
        if([keys containsObject:@"womp"]||[keys containsObject:@"powernap"])[warnings addObject:@"Network wake and/or background updates may no longer work."];
        NSString *folder=[parent stringByAppendingPathComponent:[@"AutoOC-SleepFix-" stringByAppendingString:NSUUID.UUID.UUIDString]];
        NSError *err=nil;if(![NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:NO attributes:nil error:&err]){[self reply:ident result:nil error:err.localizedDescription];return;}
        // Fixed literal commands only; all substituted profile flags, keys and numeric values are allowlisted above.
        NSString *pre=@"#!/bin/bash\nset -euo pipefail\nif [[ \"$(/usr/sbin/sysctl -n hw.optional.arm64 2>/dev/null || echo 0)\" == \"1\" ]]; then echo 'Intel-only script; aborted.'; exit 1; fi\nprintf '%s\\n' 'These commands alter Intel macOS sleep/power settings. Use on the same machine only.' 'Save all work first. Press y and Enter to proceed:'\nread -r answer\n[[ \"$answer\" == \"y\" || \"$answer\" == \"Y\" ]] || exit 0\n/usr/bin/sudo -v\n";
        NSString *suffix=@"\n/usr/bin/pmset -g custom\nprintf '%s\\n' 'Done; test sleep manually.'\n";
        NSString *applyPath=[folder stringByAppendingPathComponent:@"Apply-SleepFix.command"],*rollbackPath=[folder stringByAppendingPathComponent:@"Rollback-SleepFix.command"];
        NSString *applyText=[NSString stringWithFormat:@"%@%@%@",pre,[apply componentsJoinedByString:@"\n"],suffix];
        NSString *rollbackText=[NSString stringWithFormat:@"%@%@%@",pre,[rollback componentsJoinedByString:@"\n"],suffix];
        NSString *readme=[NSString stringWithFormat:@"AutoOC: reversible sleep settings\n%@\n\n%@\n\nApply: manually run Apply-SleepFix.command; Rollback: manually run Rollback-SleepFix.command on the same computer.\n",[changes componentsJoinedByString:@"\n"],[warnings componentsJoinedByString:@"\n"]];
        BOOL ok=[applyText writeToFile:applyPath atomically:YES encoding:NSUTF8StringEncoding error:&err]&&[rollbackText writeToFile:rollbackPath atomically:YES encoding:NSUTF8StringEncoding error:&err]&&[readme writeToFile:[folder stringByAppendingPathComponent:@"README.txt"] atomically:YES encoding:NSUTF8StringEncoding error:&err];
        ok=ok&&[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0755} ofItemAtPath:applyPath error:&err]&&[NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0755} ofItemAtPath:rollbackPath error:&err];
        if(!ok){[NSFileManager.defaultManager removeItemAtPath:folder error:nil];[self reply:ident result:nil error:ErrorText(err,@"Could not write script pair")];return;}
        dispatch_async(dispatch_get_main_queue(),^{[self grant:folder directory:YES];[self reply:ident result:@{@"path":folder,@"apply":applyPath,@"rollback":rollbackPath,@"changes":changes,@"warnings":warnings} error:nil];});
    });
}
- (void)stress:(id)ident args:(NSDictionary*)a {
    NSString *mode=Str(a[@"mode"]);id input=a[@"seconds"];
    if(![@[@"cpu",@"gpu",@"memory"] containsObject:mode]||
       ![input isKindOfClass:NSNumber.class]||CFGetTypeID((__bridge CFTypeRef)input)==CFBooleanGetTypeID()||
       [input doubleValue] != (double)[input integerValue]||[input integerValue]<5||[input integerValue]>30){
        [self reply:ident result:nil error:@"Choose CPU, GPU or memory and a duration between 5 and 30 seconds."];return;
    }
    NSInteger sec=[input integerValue];NSString *helper=[NSBundle.mainBundle pathForResource:@"StressProbe" ofType:nil];
    if(!helper||![NSFileManager.defaultManager isExecutableFileAtPath:helper]){
        [self reply:ident result:nil error:@"Bundled StressProbe is unavailable."];return;
    }
    NSAlert *notice=[NSAlert new];notice.messageText=@"Run a short hardware stress test?";
    notice.informativeText=[NSString stringWithFormat:@"The %@ test will intentionally load hardware for up to %ld seconds and may heat the computer, slow other applications or drain the battery. Save your work and keep ventilation clear. The test stops on its thermal limit or timeout; it does not change settings.",mode,(long)sec];
    [notice addButtonWithTitle:@"Start test"];[notice addButtonWithTitle:@"Cancel"];
    if([notice runModal]!=NSAlertFirstButtonReturn){[self reply:ident result:nil error:@"Cancelled"];return;}
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        NSDictionary *r=RunTask(helper,@[mode,[NSString stringWithFormat:@"%ld",(long)sec]],45,NO);
        id result=[NSJSONSerialization JSONObjectWithData:r[@"data"] options:0 error:nil];
        if([r[@"status"]integerValue]!=0){[self reply:ident result:result error:Str(r[@"text"]).length?Str(r[@"text"]):@"Stress test interrupted or failed"];return;}
        [self reply:ident result:result?:r[@"text"] error:nil];
    });
}
- (void)validate:(id)ident args:(NSDictionary*)a {
    NSString *validator=Canonical(Str(a[@"validator"])),*config=Canonical(Str(a[@"config"]));
    if(!validator||!config||![self granted:validator]||![self granted:config]||![validator.lastPathComponent isEqualToString:@"ocvalidate"]||![NSFileManager.defaultManager isExecutableFileAtPath:validator]||![config.pathExtension.lowercaseString isEqualToString:@"plist"]){[self reply:ident result:nil error:@"Choose an executable ocvalidate and config.plist."];return;}
    NSAlert *alert=[NSAlert new];alert.messageText=@"Run selected ocvalidate?";alert.informativeText=validator;[alert addButtonWithTitle:@"Validate"];[alert addButtonWithTitle:@"Cancel"];
    if([alert runModal]!=NSAlertFirstButtonReturn){[self reply:ident result:nil error:@"Cancelled"];return;}
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^{NSDictionary *r=RunTask(validator,@[config],60,NO);[self reply:ident result:@{@"status":r[@"status"],@"text":r[@"text"]} error:nil];});
}
- (void)listAssets:(id)ident args:(NSDictionary*)a {
    NSString *repo=Str(a[@"repo"]);if(![OfficialRepos()containsObject:repo]){[self reply:ident result:nil error:@"Official repository not in catalog"];return;}
    NSURL *url=[NSURL URLWithString:[NSString stringWithFormat:@"https://api.github.com/repos/%@/releases/latest",repo]];
    NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];[req setValue:@"AutoOC/1.0" forHTTPHeaderField:@"User-Agent"];[req setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];req.timeoutInterval=40;
    [[NSURLSession.sharedSession dataTaskWithRequest:req completionHandler:^(NSData *data,NSURLResponse *r,NSError *error){
        if(error||[(NSHTTPURLResponse*)r statusCode]!=200){[self reply:ident result:nil error:ErrorText(error,@"GitHub release unavailable")];return;}
        NSDictionary *release=Dict([NSJSONSerialization JSONObjectWithData:data options:0 error:nil]);NSMutableArray *items=[NSMutableArray array];
        for(NSDictionary *asset in Arr(release[@"assets"])){
            if(![asset isKindOfClass:NSDictionary.class])continue;
            NSString *name=Str(asset[@"name"]),*u=Str(asset[@"browser_download_url"]);id aid=asset[@"id"];
            if(!name.length||![name.lastPathComponent isEqualToString:name]||![@[@"zip",@"dmg",@"pkg",@"gz",@"xz"]containsObject:name.pathExtension.lowercaseString]||![u hasPrefix:[NSString stringWithFormat:@"https://github.com/%@/releases/download/",repo]]||![aid isKindOfClass:NSNumber.class])continue;
            [items addObject:@{@"id":aid,@"name":name,@"url":u,@"size":asset[@"size"]?:@0,@"digest":Str(asset[@"digest"])}];
        }
        dispatch_async(dispatch_get_main_queue(),^{for(NSDictionary *asset in items)self.assets[[NSString stringWithFormat:@"%@:%@",repo,asset[@"id"]]]=asset;[self reply:ident result:items error:nil];});
    }]resume];
}
- (void)download:(id)ident args:(NSDictionary*)a {
    NSString *repo=Str(a[@"repo"]);id assetID=a[@"assetID"]?:a[@"id"];NSDictionary *asset=self.assets[[NSString stringWithFormat:@"%@:%@",repo,assetID]];
    if(!asset||![OfficialRepos()containsObject:repo]){[self reply:ident result:nil error:@"Select an asset from the official release first"];return;}
    NSString *folder=Downloads(),*name=Str(asset[@"name"]),*dest=[folder stringByAppendingPathComponent:name];
    if([NSFileManager.defaultManager fileExistsAtPath:dest]){[self reply:ident result:nil error:@"File already exists in Downloads"];return;}
    NSURL *url=[NSURL URLWithString:asset[@"url"]];NSMutableURLRequest *req=[NSMutableURLRequest requestWithURL:url];req.timeoutInterval=120;[req setValue:@"AutoOC/1.0" forHTTPHeaderField:@"User-Agent"];
    [[NSURLSession.sharedSession downloadTaskWithRequest:req completionHandler:^(NSURL *location,NSURLResponse *response,NSError *error){
        if(error||!location||[(NSHTTPURLResponse*)response statusCode]!=200||![response.URL.scheme.lowercaseString isEqualToString:@"https"]||![@[@"github.com",@"release-assets.githubusercontent.com",@"objects.githubusercontent.com",@"github-releases.githubusercontent.com"]containsObject:response.URL.host.lowercaseString]){[self reply:ident result:nil error:ErrorText(error,@"Download failed")];return;}
        NSFileHandle *handle=[NSFileHandle fileHandleForReadingFromURL:location error:nil];if(!handle){[self reply:ident result:nil error:@"Could not read downloaded file"];return;}
        CC_SHA256_CTX ctx;CC_SHA256_Init(&ctx);unsigned long long size=0;while(YES){@autoreleasepool{NSData *bytes=[handle readDataOfLength:1024*1024];if(!bytes.length)break;size+=bytes.length;CC_SHA256_Update(&ctx,bytes.bytes,(CC_LONG)bytes.length);}}[handle closeFile];
        unsigned char digest[CC_SHA256_DIGEST_LENGTH];CC_SHA256_Final(digest,&ctx);NSMutableString *hex=[NSMutableString string];for(int i=0;i<CC_SHA256_DIGEST_LENGTH;i++)[hex appendFormat:@"%02x",digest[i]];
        NSString *expected=Str(asset[@"digest"]);if((expected.length&&![expected.lowercaseString isEqualToString:[@"sha256:" stringByAppendingString:hex]])||size!=[asset[@"size"]unsignedLongLongValue]){
            [self reply:ident result:nil error:@"Size/hash mismatch; file not saved"];return;
        }
        NSError *e=nil;if(![NSFileManager.defaultManager moveItemAtURL:location toURL:[NSURL fileURLWithPath:dest] error:&e]){[self reply:ident result:nil error:e.localizedDescription];return;}
        dispatch_async(dispatch_get_main_queue(),^{[self grant:dest directory:NO];[self reply:ident result:@{@"path":dest,@"downloaded":dest,@"sha256":hex,@"hash":hex,@"verified":@(expected.length>0),@"verification":expected.length?@"SHA-256 matches publisher digest":@"No published digest; SHA-256 calculated locally",@"size":@(size)} error:nil];});
    }]resume];
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)msg {
    if(![msg.name isEqualToString:@"autooc"]||!msg.frameInfo.mainFrame)return;
    NSURL *url=msg.frameInfo.request.URL;NSString *path=Canonical(url.path);
    if(!url.isFileURL||!path||!Within(path,self.localRoot))return;
    NSDictionary *body=Dict(msg.body);id ident=body[@"id"];
    if(![ident isKindOfClass:NSNumber.class]&&![ident isKindOfClass:NSString.class])return;
    NSString *op=Str(body[@"op"]);NSDictionary *args=Dict(body[@"args"]);
    if([op isEqualToString:@"choose"]){[self choose:ident args:args];}
    else if([op isEqualToString:@"run"]){[self run:ident args:args];}
    else if([op isEqualToString:@"disks"]){[self disks:ident];}
    else if([op isEqualToString:@"sleep"]){[self sleepDiagnostics:ident];}
    else if([op isEqualToString:@"sleepFix"]){[self sleepFix:ident args:args];}
    else if([op isEqualToString:@"stress"]){[self stress:ident args:args];}
    else if([op isEqualToString:@"graphics"]){dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{[self reply:ident result:Graphics() error:nil];});}
    else if([op isEqualToString:@"export"]){[self exportReport:ident args:args];}
    else if([op isEqualToString:@"openOfficial"]){NSURL *u=[NSURL URLWithString:Str(args[@"url"])];BOOL ok=OfficialURL(u)&&[NSWorkspace.sharedWorkspace openURL:u];[self reply:ident result:@(ok) error:ok?nil:@"Official source not in catalog"];}
    else if([op isEqualToString:@"reveal"]){NSString *p=Canonical(Str(args[@"path"]));if(p&&[self granted:p]){[NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:p]]];[self reply:ident result:@YES error:nil];}else [self reply:ident result:nil error:@"Choose the file first"];}
    else if([op isEqualToString:@"plistRead"]){[self plistRead:ident args:args];}
    else if([op isEqualToString:@"plistCopy"]){[self plistCopy:ident args:args];}
    else if([op isEqualToString:@"ocvalidate"]){[self validate:ident args:args];}
    else if([op isEqualToString:@"listAssets"]){[self listAssets:ident args:args];}
    else if([op isEqualToString:@"download"]){[self download:ident args:args];}
    else if([op isEqualToString:@"language"]){[self reply:ident result:@{@"preferred":NSLocale.preferredLanguages.firstObject?:@"ru",@"systemVersion":NSProcessInfo.processInfo.operatingSystemVersionString,@"architecture":ArmHost()?@"arm64":@"x86_64"} error:nil];}
    else [self reply:ident result:nil error:@"Unsupported operation"];
}
@end
