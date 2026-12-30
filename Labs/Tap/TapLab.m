#include "VoiceTap.h"
#import <AppKit/AppKit.h>
#include <libproc.h>
#import <Foundation/Foundation.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#import <AVFoundation/AVFoundation.h>
#include <unistd.h>
#include <signal.h>
#include <poll.h>
static volatile sig_atomic_t done=0;
static void finish(int code) { done=1; }
#include <string.h>
#include <math.h>

typedef AudioObjectID ID;
static const ID sys = kAudioObjectSystemObject;
static const UInt32 global = kAudioObjectPropertyScopeGlobal, inScope = kAudioObjectPropertyScopeInput, outScope = kAudioObjectPropertyScopeOutput;
static AudioObjectPropertyAddress addr(UInt32 k, UInt32 scope) {
    return (AudioObjectPropertyAddress){k,scope,kAudioObjectPropertyElementMain};
}
static UInt32 value(ID id, UInt32 key, UInt32 scope) {
    UInt32 n=4,x=0; AudioObjectPropertyAddress a=addr(key,scope);
    return AudioObjectGetPropertyData(id,&a,0,NULL,&n,&x) ? 0 : x;
}
static NSArray<NSNumber *> *ids(ID id, UInt32 key, UInt32 scope) {
    AudioObjectPropertyAddress a=addr(key,scope);
    UInt32 n=0;
    if (AudioObjectGetPropertyDataSize(id,&a,0,NULL,&n) || n==0 || n>65536) return @[];
    ID buf[n/sizeof(ID)];
    if (AudioObjectGetPropertyData(id,&a,0,NULL,&n,buf)) return @[];
    NSMutableArray *list=[NSMutableArray array];
    for (int i=0;i<n/sizeof(ID);i++) [list addObject:@(buf[i])];
    return list;
}
static id object(ID id, UInt32 key) {
    AudioObjectPropertyAddress a=addr(key,global);
    CFTypeRef x=NULL; UInt32 n=sizeof(x);
    if (AudioObjectGetPropertyData(id,&a,0,NULL,&n,&x)) return nil;
    return CFBridgingRelease(x);
}
static ID device(NSString *uid) {
    for (NSNumber *n in ids(sys,kAudioHardwarePropertyDevices,global))
        if ([object(n.unsignedIntValue,kAudioDevicePropertyDeviceUID) isEqual:uid]) return n.unsignedIntValue;
    return 0;
}
static NSArray *defaults(void) {
    return @[@(value(sys,kAudioHardwarePropertyDefaultInputDevice,global)),
             @(value(sys,kAudioHardwarePropertyDefaultOutputDevice,global)),
             @(value(sys,kAudioHardwarePropertyDefaultSystemOutputDevice,global))];
}
static ID own(void) {
    pid_t pid=getpid(); ID id=0; UInt32 n=4;
    AudioObjectPropertyAddress a=addr(kAudioHardwarePropertyTranslatePIDToProcessObject,global);
    OSStatus err=AudioObjectGetPropertyData(sys,&a,sizeof(pid),&pid,&n,&id);
    if (err || !id || value(id,kAudioProcessPropertyPID,global)!=pid) return 0;
    return id;
}
static double rate(ID id) {
    Float64 hz=0; UInt32 n=sizeof(hz);
    AudioObjectPropertyAddress a=addr(kAudioDevicePropertyNominalSampleRate,global);
    return AudioObjectGetPropertyData(id,&a,0,NULL,&n,&hz) ? 0 : hz;
}
static BOOL floatStreams(ID id, UInt32 scope) {
    NSArray *streams=ids(id,kAudioDevicePropertyStreams,scope);
    for (NSNumber *num in streams) {
        AudioStreamBasicDescription fmt={0}; UInt32 n=sizeof(fmt);
        AudioObjectPropertyAddress a=addr(kAudioStreamPropertyVirtualFormat,global);
        if (AudioObjectGetPropertyData(num.unsignedIntValue,&a,0,NULL,&n,&fmt) ||
            fmt.mFormatID!=kAudioFormatLinearPCM || !(fmt.mFormatFlags & kAudioFormatFlagIsFloat) ||
            fmt.mBitsPerChannel!=32 || fmt.mSampleRate!=rate(id)) return NO;
    }
    return streams.count>0;
}
static ID outputOnly(void) {
    for (NSNumber *num in ids(sys,kAudioHardwarePropertyDevices,global)) {
        ID id=num.unsignedIntValue;
        if (value(id,kAudioDevicePropertyTransportType,global)==kAudioDeviceTransportTypeBuiltIn &&
            !ids(id,kAudioDevicePropertyStreams,inScope).count && rate(id)==48000 && floatStreams(id,outScope)) return id;
    }
    return 0;
}
static BOOL safe(ID tap, ID mine) {
    CATapDescription *d=object(tap,kAudioTapPropertyDescription);
    return d && !d.exclusive && d.muteBehavior==CATapMuted && [d.processes isEqual:@[@(mine)]];
}
static double signalAt(double t) {
    if (t<0 || t>=0.8) return 0;
    double window=fmin(1.,100.*fmin(t,0.8-t));
    return 0.00001*window*sin(2*M_PI*997*t);
}
static float testPCM[48000*4];
static unsigned length=38400;
static BOOL speech=NO;
static int compare(const float *data, unsigned count) {
    unsigned a=0,b=0;
    for (unsigned i=0;i<length;i++) if (fabs(testPCM[i])>fabs(testPCM[a])) a=i;
    for (unsigned i=0;i<count;i++) if (fabs(data[i])>fabs(data[b])) b=i;
    if (b<a || b-a+length>count) { puts("incomplete or missing signal"); return 7; }
    unsigned off=b-a;
    double ref=0,err=0,extra=0,cross=0,sum=0;
    for(unsigned i=0;i<count;i++){
        double x=(i>=off && i-off<length)?testPCM[i-off]:0;
        ref+=x*x; sum+=data[i]*data[i]; cross+=x*data[i];
        err+=(x-data[i])*(x-data[i]);
        if (i<off || i>=off+length) extra+=data[i]*data[i];
    }
    printf("received=%u offset=%u reference=%u normalizedError=%.9g outsideEnergy=%.9g\n",
           count,off,length,sqrt(err/ref),extra/ref);
    double corr=cross/sqrt(ref*sum);
    printf("correlation=%.9f\n",corr);
    return ref>0 && err/ref<1e-6 ? 0 : 8;
}
static int receiveTest(ID id) {
    printf("micAuth=%ld checking format\n",(long)[AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio]);
    double hz=rate(id);
    if (hz!=48000 || !floatStreams(id,inScope) ||
        ids(id,kAudioAggregateDevicePropertySubTapList,global).count!=1 ||
        ids(id,kAudioAggregateDevicePropertyActiveSubDeviceList,global).count) return 4;
    puts("opening tap-only IO");
    static float captured[48000*6];
    __block unsigned frames=0;
    AudioDeviceIOProcID io=NULL;
    OSStatus e=AudioDeviceCreateIOProcIDWithBlock(&io,id,NULL,^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *t,AudioBufferList *out,const AudioTimeStamp *o){
        if (!in->mNumberBuffers) return;
        const AudioBuffer *b=in->mBuffers;
        if (!b->mData || !b->mNumberChannels) return;
        for(unsigned j=0;j<b->mDataByteSize/4 && frames<48000*6;j+=b->mNumberChannels)
            captured[frames++]=((float *)b->mData)[j];
    });
    printf("receiver rate=%.0f createIO=%d ",hz,e);
    if (e) return 5;
    e=AudioDeviceStart(id,io);
    printf("start=%d\n",e);
    if (!e) { usleep(1300000 + length*1000000ULL/48000); AudioDeviceStop(id,io); }
    AudioDeviceDestroyIOProcID(id,io);
    if (speech) return compare(captured,frames);
    double peak=0,best=0;
    unsigned span=hz/10;
    for(unsigned i=0;i+span<=frames;i+=span) {
        double a=0,b=0;
        for(unsigned j=0;j<span;j++) {
            double theta=2*M_PI*997*j/hz, x=captured[i+j];
            peak=fmax(peak,fabs(x));
            a+=x*cos(theta); b+=x*sin(theta);
        }
        best=fmax(best,2*hypot(a,b)/span);
    }
    printf("frames=%u peak=%.9f matched997=%.9f\n",frames,peak,best);
    return best>0.000005 && best<0.000015 ? 0 : 6;
}

static BOOL useAV=NO;
static float avSamples[48000*6];
static unsigned avCount=0;
static double firstSignal=0;
@interface TapReader : NSObject <AVCaptureAudioDataOutputSampleBufferDelegate>
@end
@implementation TapReader
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample fromConnection:(AVCaptureConnection *)connection {
    const AudioStreamBasicDescription *fmt=CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    if (!fmt || fmt->mSampleRate!=48000 || fmt->mBitsPerChannel!=32 || !(fmt->mFormatFlags&kAudioFormatFlagIsFloat) ||
        fmt->mBytesPerFrame<4 || fmt->mBytesPerFrame>8) return;
    CMBlockBufferRef data=CMSampleBufferGetDataBuffer(sample);
    if(!data) return;
    size_t bytes=0; char *ptr=NULL;
    if(CMBlockBufferGetDataPointer(data,0,&bytes,NULL,&ptr)!=noErr) return;
    unsigned available=MIN(CMSampleBufferGetNumSamples(sample),bytes/fmt->mBytesPerFrame);
    for (unsigned i=0;i<available && avCount<48000*6;i++) {
        memcpy(avSamples+avCount++,ptr+i*fmt->mBytesPerFrame,4);
        if (!firstSignal && fabsf(avSamples[avCount-1])>1e-9f) firstSignal=NSProcessInfo.processInfo.systemUptime;
    }
}
@end

static int receiveAV(AVCaptureDevice *device) {
    NSError *err=nil;
    AVCaptureDeviceInput *src=[AVCaptureDeviceInput deviceInputWithDevice:device error:&err];
    AVCaptureSession *session=[AVCaptureSession new];
    if (!src || ![session canAddInput:src]) { puts("AV input unavailable"); return 9; }
    [session addInput:src];
    AVCaptureAudioDataOutput *out=[AVCaptureAudioDataOutput new];
    out.audioSettings=@{AVFormatIDKey:@(kAudioFormatLinearPCM),AVSampleRateKey:@48000,AVNumberOfChannelsKey:@2,
        AVLinearPCMBitDepthKey:@32,AVLinearPCMIsFloatKey:@YES,AVLinearPCMIsNonInterleaved:@NO};
    if (![session canAddOutput:out]) return 9;
    [session addOutput:out];
    TapReader *reader=[TapReader new];
    dispatch_queue_t q=dispatch_queue_create("VCALL.Lab.Audio",DISPATCH_QUEUE_SERIAL);
    [out setSampleBufferDelegate:reader queue:q];
    [session startRunning];
    printf("AV running=%d targetOK=%d\n",session.running,[src.device.uniqueID isEqual:device.uniqueID]);
    usleep(1300000+length*1000000ULL/48000);
    [session stopRunning];
    [out setSampleBufferDelegate:nil queue:NULL];
    dispatch_sync(q,^{ (void)reader; });
    printf("firstSignal=%.6f\n",firstSignal);
    printf("AV frames=%u\n",avCount);
    return compare(avSamples,avCount);
}

static int receiver(NSString *uid, BOOL readSignal) {
    if (![uid hasPrefix:@"local.vcall.taplab."] && !(useAV && [uid isEqual:@"local.vcall.voice.stream.v1"])) return 4;
    ID id=device(uid);
    AVCaptureDevice *selected=nil; BOOL av=NO;
    for (AVCaptureDevice *d in [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:@[AVCaptureDeviceTypeMicrophone,AVCaptureDeviceTypeExternal] mediaType:AVMediaTypeAudio position:AVCaptureDevicePositionUnspecified].devices)
        if ([d.uniqueID isEqual:uid]) { av=YES; selected=d; }
    printf("other PID=%d HAL=%u AVFoundation=%d",getpid(),id,av);
    if (!id) { puts(""); return 3; }
    AudioObjectPropertyAddress flag=addr(kAudioDevicePropertyDeviceCanBeDefaultDevice,inScope);
    UInt32 bytes=4,eligible=99;
    OSStatus status=AudioObjectGetPropertyData(id,&flag,0,NULL,&bytes,&eligible);
    printf(" inputStreams=%lu defaultEligible=%u status=%d\n",(unsigned long)ids(id,kAudioDevicePropertyStreams,inScope).count,eligible,status);
    if (useAV) {
        if (!selected || ids(id,kAudioAggregateDevicePropertySubTapList,global).count!=1 ||
            ids(id,kAudioAggregateDevicePropertyActiveSubDeviceList,global).count) return 9;
        return receiveAV(selected);
    }
    return readSignal ? receiveTest(id) : 0;
}
// Match the actual input device ID, independent of window visibility or localized labels.
enum { LabInput=1, OtherInput=2, UnknownInput=4 };
static int inputsFor(ID dev, pid_t child, NSString *root) {
    int flags=0;
    for (NSNumber *num in ids(sys,kAudioHardwarePropertyProcessObjectList,global)) {
        ID process=num.unsignedIntValue;
        if (!value(process,kAudioProcessPropertyIsRunningInput,global)) continue;
        pid_t pid=value(process,kAudioProcessPropertyPID,global);
        if (child>0) {
            if (pid!=child) continue;
        } else {
            char path[PROC_PIDPATHINFO_MAXSIZE]={0};
            if (!root || proc_pidpath(pid,path,sizeof(path))<=0 ||
                ![[NSString stringWithUTF8String:path] hasPrefix:root]) continue;
        }
        NSArray *inputs=ids(process,kAudioProcessPropertyDevices,inScope);
        if (!inputs.count) flags|=UnknownInput;
        for (NSNumber *input in inputs) flags|=input.unsignedIntValue==dev ? LabInput : OtherInput;
    }
    return flags;
}

static BOOL labRunning(ID dev) {
    return value(dev,kAudioDevicePropertyDeviceIsRunningSomewhere,global)!=0;
}
static int observe(ID dev, NSArray *initial) {
    NSRunningApplication *app=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.openai.codex"].firstObject;
    NSString *root=[app.bundleURL.path stringByAppendingString:@"/Contents/"];
    if (!root) { puts("请打开 ChatGPT 后再运行。"); return 3; }
    NSArray *labels=@[@"输入",@"输出",@"提示音输出"];
    NSArray *previous=initial;
    struct pollfd keyboard={STDIN_FILENO,POLLIN,0};
    int last=-1,streak=0,best=0,seen=0,overlap=0,longest=0;
    double start=NSProcessInfo.processInfo.systemUptime;
    const char *reason="超时";
    while (!done) @autoreleasepool {
        double elapsed=NSProcessInfo.processInfo.systemUptime-start;
        if (elapsed>=180) break;
        NSArray *current=defaults();
        for (int i=0;i<3;i++) if (![previous[i] isEqual:current[i]])
            printf("+%.1fs 系统默认%s变更 %u → %u，继续静音观察\n",elapsed,
                   [labels[i] UTF8String],[previous[i] unsignedIntValue],[current[i] unsignedIntValue]);
        previous=current;
        int flags=inputsFor(dev,0,root);
        BOOL running=labRunning(dev);
        int state=flags|(running?8:0);
        if (state!=last) printf("+%.1fs 测试设备运行=%d  ChatGPT 输入活跃=%d  路由=%s\n",
            elapsed,running,!!flags,flags==LabInput?"测试设备":flags==OtherInput?"其他设备":
            flags==UnknownInput?"系统未返回设备":flags?"多路或不完整":"无");
        last=state;
        overlap=running && flags==UnknownInput ? overlap+1 : 0;
        longest=MAX(longest,overlap);
        if (overlap==4) puts("测试设备与 ChatGPT 输入同时活跃，系统未提供直接归属。");
        seen|=flags;
        streak=running && flags==LabInput ? streak+1 : 0;
        best=MAX(best,streak);
        if (streak==4) puts("已连续观察到 ChatGPT 仅使用测试输入。此轮未发送语音。");
        int event=poll(&keyboard,1,250);
        if (event!=0) { reason=event>0 && (keyboard.revents&POLLIN) ? "回车" : "终端中断"; break; }
    }
    printf("结束原因=%s  连续命中最多=%d 次\n",done?"中断":reason,best);
    if (best>=4) return 0;
    if (longest>=4) { puts("检测到同步活动，尚未确认收到语音。"); return 4; }
    puts(seen&LabInput ? "测试输入短暂活跃或与其他输入同时活跃。" :
        seen&OtherInput ? "仅检测到其他输入，未确认测试设备。" : "未能确定 ChatGPT 的活动输入。");
    return 2;
}

static BOOL voiceReady(ID dev, NSString *root) {
    int flags=inputsFor(dev,0,root);
    return labRunning(dev) && (flags==LabInput || flags==UnknownInput);
}

static unsigned sendOnce(ID sink, ID tap, ID mine, ID dev, NSString *root) {
    AudioDeviceIOProcID sender=NULL;
    __block unsigned sent=0;
    if (!sink || !safe(tap,mine) || !labRunning(dev)) return 0;
    OSStatus e=AudioDeviceCreateIOProcIDWithBlock(&sender,sink,NULL,^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *t,AudioBufferList *out,const AudioTimeStamp *o){
        UInt32 frames=0;
        for(UInt32 i=0;i<out->mNumberBuffers;i++) {
            AudioBuffer *buf=&out->mBuffers[i];
            if (!buf->mData || !buf->mNumberChannels) continue;
            frames=buf->mDataByteSize/4/buf->mNumberChannels;
            for(UInt32 j=0;j<frames;j++) for(UInt32 c=0;c<buf->mNumberChannels;c++)
                ((float *)buf->mData)[j*buf->mNumberChannels+c]=sent+j>=9600 && sent+j-9600<length ? testPCM[sent+j-9600] : 0;
        }
        sent+=frames;
    });
    if (e || !sender) return 0;
    BOOL started=NO,ok=NO;
    if (!done && safe(tap,mine) && (!root || voiceReady(dev,root))) {
        started=AudioDeviceStart(sink,sender)==noErr;
        ok=started;
        for (unsigned i=0;ok && i<20+length/960;i++) {
            usleep(20000);
            ok=!done && safe(tap,mine) && (!root || voiceReady(dev,root));
        }
    }
    if (started) AudioDeviceStop(sink,sender);
    AudioDeviceDestroyIOProcID(sink,sender);
    return ok ? sent : 0;
}

static int voiceTrial(ID dev, ID sink, ID tap, ID mine) {
    NSRunningApplication *app=[NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.openai.codex"].firstObject;
    NSString *root=[app.bundleURL.path stringByAppendingString:@"/Contents/"];
    if (!root || !safe(tap,mine) || rate(dev)!=48000 || !floatStreams(dev,inScope)) return 3;
    puts("等待 Voice 接通。3 分钟内按空回车可取消。");
    struct pollfd key={STDIN_FILENO,POLLIN,0};
    int stable=0,result=2;
    BOOL attempted=NO;
    double start=NSProcessInfo.processInfo.systemUptime;
    while (!done && NSProcessInfo.processInfo.systemUptime-start<180) @autoreleasepool {
        if (!attempted) {
            stable=voiceReady(dev,root) ? stable+1 : 0;
            if (stable==5) puts("检测到同步活动。确认已接通后，输入 1 再回车发送一次合成短句。");
        }
        int event=poll(&key,1,200);
        if (!event) continue;
        char line[16];
        if (event<0 || !(key.revents&POLLIN) || !fgets(line,sizeof(line),stdin) || attempted ||
            strcmp(line,"1\n")!=0) break;
        if (stable<5 || !voiceReady(dev,root)) { puts("尚未就绪，未发送。"); continue; }
        attempted=YES;
        // Only the explicit live test raises the synthetic marker to -14 dBFS.
        for (unsigned i=0;i<length;i++) testPCM[i]*=20000.f;
        unsigned sent=sendOnce(sink,tap,mine,dev,root);
        result=sent>=9600+length ? 0 : 10;
        puts(result ? "发送中断，不重试。" : "已输出合成短句一次。请听 Voice 回复。");
        puts("请结束通话、选回原麦克风，再按回车移除设备。");
        start=NSProcessInfo.processInfo.systemUptime-90;
    }
    return result;
}

static BOOL liveTrial=NO;
static int run(BOOL privateTap, BOOL privateDevice, BOOL test, BOOL hold) {
    NSArray *initial=defaults();
    ID mine=own(),tap=0,dev=0;
    if (!mine) { puts("No own process object"); return 1; }
    NSString *uid=[@"local.vcall.taplab." stringByAppendingString:NSUUID.UUID.UUIDString];
    ID sink=test ? outputOnly() : 0;
    if (test && !sink) return 1;
    CATapDescription *desc=test ?
        [[CATapDescription alloc] initWithProcesses:@[@(mine)] andDeviceUID:object(sink,kAudioDevicePropertyDeviceUID) withStream:0] :
        [[CATapDescription alloc] initStereoMixdownOfProcesses:@[@(mine)]];
    desc.privateTap=privateTap;
    desc.muteBehavior=CATapMuted;
    desc.name=@"VCALL lab (synthetic only)";
    desc.processRestoreEnabled=NO;
    printf("owner PID=%d tapPrivate=%d devicePrivate=%d uid=%s\n",getpid(),privateTap,privateDevice,uid.UTF8String);
    int result=1;
    unsigned sent=0;
    if (!speech) for(unsigned i=0;i<length;i++) testPCM[i]=signalAt(i/48000.);
    @try {
        OSStatus e=AudioHardwareCreateProcessTap(desc,&tap);
        printf("createTap=%d id=%u\n",e,tap);
        if (e || !tap) return 1;
        NSString *tapUID=object(tap,kAudioTapPropertyUID);
        if (!tapUID) return 1;
        NSDictionary *cfg=@{@kAudioAggregateDeviceUIDKey:uid,@kAudioAggregateDeviceNameKey:@"VCALL Lab (synthetic only)",
            @kAudioAggregateDeviceIsPrivateKey:@(privateDevice),@kAudioAggregateDeviceIsStackedKey:@NO,
            @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:tapUID,@kAudioSubTapDriftCompensationKey:@NO}]};
        e=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)cfg,&dev);
        printf("createAggregate=%d id=%u\n",e,dev);
        if (e || !dev) return 1;
        usleep(450000);
        printf("owner inputStreams=%lu subTaps=%lu\n",(unsigned long)ids(dev,kAudioDevicePropertyStreams,inScope).count,(unsigned long)ids(dev,kAudioAggregateDevicePropertySubTapList,global).count);
        if (liveTrial) return voiceTrial(dev,sink,tap,mine);
        if (hold) return observe(dev,initial);
        if (![defaults() isEqual:initial]) return 1;
        NSTask *child=[NSTask new];
        child.executableURL=NSBundle.mainBundle.executableURL;
        child.arguments=@[useAV ? @"listenAV":speech ? @"listen":test ? @"read":@"inspect",uid];
        NSError *err=nil;
        if (![child launchAndReturnError:&err]) { puts(err.localizedDescription.UTF8String); return 1; }
        if (test) {
            usleep(650000);
            int route=inputsFor(dev,child.processIdentifier,nil);
            printf("childInputActive=%d deviceRunning=%d directID=%d\n",!!route,labRunning(dev),route==LabInput);
            printf("mutedSelf=%d outputOnly=%u childRunning=%d\n",safe(tap,mine),sink,child.running);
            if (sink && safe(tap,mine) && child.running && [defaults() isEqual:initial]) {
                sent=sendOnce(sink,tap,mine,dev,nil);
                printf("sentFramesIncludingSilence=%u\n",sent);
            }
        }
        for(int i=0;i<100 && child.running;i++) usleep(50000);
        if (child.running) [child terminate];
        [child waitUntilExit];
        result=child.terminationStatus;
        if (test && sent<9600+length) result=10;
    } @finally {

        if (dev) printf("destroyAggregate=%d\n",AudioHardwareDestroyAggregateDevice(dev));
        if (tap) printf("destroyTap=%d\n",AudioHardwareDestroyProcessTap(tap));
        usleep(250000);
        printf("removed=%d defaultsUnchanged=%d\n",!device(uid),[defaults() isEqual:initial]);
    }
    return result;
}
// Exercise the shipping queue, renderer, and device with a synthetic marker.
// Receiver is a separate process. Never select or open a physical microphone.
static int bridge(BOOL compatible) {
    NSArray *initial=defaults();
    VCDevice *d=vcOpen();
    if (!d) return 11;
    VCStream *stream=vcStreamNew();
    int result=12;
    NSTask *child=[NSTask new];
    @try {
        usleep(500000);
        if (!stream || !vcHealthy(d) || vcRunning(d) || length%3) return 12;
        // Mirror VerifiedDevice: the real app primes and verifies this device before use.
        if (!vcPilot(d)) { puts("pilot failed"); return 18; }
        for (int i=0;i<100 && vcRunning(d);i++) usleep(10000);
        if (vcRunning(d) || !vcHealthy(d)) return 19;
        float source[64000];
        for (unsigned i=0;i<length/3;i++) source[i]=testPCM[i*3+2]*16384.f;
        float silence[3200]={0};
        if (!vcAppend(stream,silence,compatible ? 3200 : 384)) return 13;
        unsigned prefix=MIN(16000,length/3);
        if (!vcAppend(stream,source,prefix)) return 13;
        child.executableURL=NSBundle.mainBundle.executableURL;
        child.arguments=@[@"listenAV",@"local.vcall.voice.stream.v1"];
        if (![child launchAndReturnError:NULL]) return 14;
        for(int i=0;i<1500 && !vcRunning(d) && child.running;i++) usleep(2000);
        if (!vcRunning(d)) return 15;
        printf("deviceReady=%.6f\n",NSProcessInfo.processInfo.systemUptime);
        usleep(compatible ? 450000 : 26000);
        if (!child.running || !vcStart(d,stream)) return 15;
        for (unsigned offset=prefix;offset<length/3;) {
            unsigned n=MIN(1600,length/3-offset);
            if (!vcAppend(stream,source+offset,n) || !vcHealthy(d)) return 16;
            offset+=n;
            usleep(100000);
        }
        for(int i=0;i<30 && vcPending(stream);i++) {
            if (!vcHealthy(d)) return 17;
            usleep(100000);
        }
        usleep(120000);
        printf("beforeStop=%d\n",vcRendered(d));
        vcStop(d);
        for(int i=0;i<60 && child.running;i++) usleep(50000);
        if (!child.running && !vcPending(stream)) result=child.terminationStatus;
    } @finally {
        printf("rendered=%d pending=%u\n",vcRendered(d),stream?vcPending(stream):0);
        if (child.running) [child terminate];
        vcClose(d);
        vcStreamFree(stream);
        usleep(300000);
        printf("removed=%d defaultsUnchanged=%d\n",!device(@"local.vcall.voice.stream.v1"),[defaults() isEqual:initial]);
    }
    return result;
}
int main(int argc, char **argv) {
    @autoreleasepool {
        setbuf(stdout,NULL);
        useAV=(argc==2 && !strcmp(argv[1],"av")) || (argc==3 && !strcmp(argv[1],"listenAV"));
        liveTrial=argc==3 && !strcmp(argv[1],"voice");
        BOOL compatible=argc==2 && !strcmp(argv[1],"bridge-compatible");
        BOOL bridgeTest=compatible || (argc==2 && !strcmp(argv[1],"bridge"));
        if (bridgeTest || liveTrial || useAV || (argc==2 && !strcmp(argv[1],"speech")) || (argc==3 && !strcmp(argv[1],"listen"))) {
            NSString *path=[NSBundle.mainBundle.bundlePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"fixture.f32"];
            NSData *data=[NSData dataWithContentsOfFile:liveTrial ? @(argv[2]) : path];
            if (data.length<48000 || data.length>sizeof(testPCM) || data.length%4) return 65;
            speech=YES;
            length=(unsigned)data.length/4;
            memcpy(testPCM,data.bytes,data.length);
            for (unsigned i=0;i<length;i++) if (!isfinite(testPCM[i]) || fabs(testPCM[i])>0.00001001) return 65;
            if (bridgeTest) return bridge(compatible);
            if (argc==3 && !liveTrial) return receiver(@(argv[2]),YES);
        }
        if (argc==3 && (!strcmp(argv[1],"inspect") || !strcmp(argv[1],"read")))
            return receiver(@(argv[2]),!strcmp(argv[1],"read"));
        signal(SIGINT,finish); signal(SIGTERM,finish); signal(SIGHUP,finish);
        if (argc==2 && !strcmp(argv[1],"hold")) return run(NO,NO,NO,YES);
        if (liveTrial || (argc==2 && (speech || !strcmp(argv[1],"signal")))) return run(NO,NO,YES,NO);
        if (argc==2 && !strcmp(argv[1],"private")) return run(YES,YES,NO,NO);
        if (argc==2 && !strcmp(argv[1],"mixed")) return run(YES,NO,NO,NO);
        if (argc==2 && !strcmp(argv[1],"public")) return run(NO,NO,NO,NO);
        return 64;
    }
}
