#import <Foundation/Foundation.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <CoreAudio/CoreAudio.h>
#include "VoiceTap.h"
#include <unistd.h>
#include <stdatomic.h>
#include <mach/mach_time.h>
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
    if (AudioObjectGetPropertyDataSize(id,&a,0,NULL,&n) || n==0 || n>65536 || n%sizeof(ID)) return @[];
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
static NSString *const uid=@"local.vcall.voice.stream.v1";
struct VCDevice {
    ID mine,sink,tap,dev;
    AudioDeviceIOProcID io;
    _Atomic uint64_t deadline, lastRender;
    _Atomic bool rendered;
    uint64_t ticks;
};
uint32_t vcDeviceID(VCDevice *d) { return d ? d->dev : 0; }
bool vcRunning(VCDevice *d) {
    return d && value(d->dev,kAudioDevicePropertyDeviceIsRunningSomewhere,global);
}
bool vcHealthy(VCDevice *d) {
    if (!d || !safe(d->tap,d->mine) || rate(d->sink)!=48000 || rate(d->dev)!=48000 ||
        ![object(d->dev,kAudioDevicePropertyDeviceUID) isEqual:uid] ||
        ids(d->dev,kAudioAggregateDevicePropertySubTapList,global).count!=1 ||
        ![object(d->dev,kAudioAggregateDevicePropertyTapList) isEqual:@[object(d->tap,kAudioTapPropertyUID) ?: @""]] ||
        ids(d->dev,kAudioAggregateDevicePropertyActiveSubDeviceList,global).count ||
        !floatStreams(d->sink,outScope) || !floatStreams(d->dev,inScope)) return false;
    if (d->io) {
        uint64_t now=mach_continuous_time();
        // Never renew the safety deadline on a stalled output callback.
        uint64_t last=atomic_load(&d->lastRender);
        if (now>=atomic_load(&d->deadline) || (now>last && now-last>=d->ticks)) return false;
        atomic_store(&d->deadline,now+d->ticks);
    }
    return true;
}
void vcStop(VCDevice *d) {
    if (!d || !d->io) return;
    atomic_store(&d->deadline,0);
    AudioDeviceStop(d->sink,d->io);
    AudioDeviceDestroyIOProcID(d->sink,d->io);
    d->io=NULL;
}
void vcClose(VCDevice *d) {
    if (!d) return;
    vcStop(d);
    if (d->dev) AudioHardwareDestroyAggregateDevice(d->dev);
    if (d->tap) AudioHardwareDestroyProcessTap(d->tap);
    free(d);
}
VCDevice *vcOpen(void) {
    if (device(uid)) return NULL; // Never adopt another process's aggregate.
    ID sink=outputOnly(),mine=own();
    if (!sink || !mine) return NULL;
    NSString *output=object(sink,kAudioDevicePropertyDeviceUID);
    if (!output) return NULL;
    VCDevice *d=calloc(1,sizeof(*d));
    if (!d) return NULL;
    d->sink=sink; d->mine=mine;
    mach_timebase_info_data_t clock;
    mach_timebase_info(&clock);
    d->ticks=800000000ULL*clock.denom/clock.numer;
    CATapDescription *desc=[[CATapDescription alloc] initWithProcesses:@[@(mine)] andDeviceUID:output withStream:0];
    desc.privateTap=NO;
    desc.muteBehavior=CATapMuted;
    desc.name=@"VCALL Voice";
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 260000
    if (@available(macOS 26.0,*)) desc.processRestoreEnabled=NO;
#endif
    if (AudioHardwareCreateProcessTap(desc,&d->tap)) { vcClose(d); return NULL; }
    NSString *tapUID=object(d->tap,kAudioTapPropertyUID);
    if (!tapUID) { vcClose(d); return NULL; }
    NSDictionary *cfg=@{@kAudioAggregateDeviceUIDKey:uid,@kAudioAggregateDeviceNameKey:@"VCALL Voice",
        @kAudioAggregateDeviceIsPrivateKey:@NO,@kAudioAggregateDeviceIsStackedKey:@NO,
        @kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:tapUID,@kAudioSubTapDriftCompensationKey:@NO}]};
    if (AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)cfg,&d->dev)) { vcClose(d); return NULL; }
    return d;
}
static bool startIO(VCDevice *d, VCStream *s, bool pilot) {
    if (!s || !d || d->io || !vcRunning(d) || !vcHealthy(d)) return false;
    uint64_t started=mach_continuous_time();
    atomic_store(&d->lastRender,started);
    atomic_store(&d->rendered,false);
    atomic_store(&d->deadline,started+d->ticks);
    OSStatus e=AudioDeviceCreateIOProcIDWithBlock(&d->io,d->sink,NULL,
        ^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *t,AudioBufferList *out,const AudioTimeStamp *o){
        unsigned frames=0;
        for (unsigned i=0;i<out->mNumberBuffers;i++) {
            AudioBuffer b=out->mBuffers[i];
            if (!b.mData || !b.mNumberChannels) continue;
            memset(b.mData,0,b.mDataByteSize);
            unsigned n=b.mDataByteSize/sizeof(float)/b.mNumberChannels;
            if (!frames || n<frames) frames=n;
        }
        uint64_t tick=mach_continuous_time();
        if (!frames || tick>=atomic_load(&d->deadline) || tick-atomic_load(&d->lastRender)>=d->ticks) return;
        atomic_store(&d->lastRender,tick);
        atomic_store(&d->rendered,true);
        float tmp[512];
        for (unsigned j=0;j<frames;j+=512) {
            unsigned count=MIN(512,frames-j);
            vcRender(s,tmp,count);
#ifdef VCALL_SYNTHETIC_TEST
            // Keep the lab output at -100 dBFS without making speech look silent to the queue.
            if (!pilot) for (unsigned k=0;k<count;k++) tmp[k]/=16384.f;
#endif
            for (unsigned i=0;i<out->mNumberBuffers;i++) {
                AudioBuffer b=out->mBuffers[i];
                if (!b.mData || !b.mNumberChannels || b.mDataByteSize/4/b.mNumberChannels<j+count) continue;
                for (unsigned k=0;k<count;k++) for (unsigned c=0;c<b.mNumberChannels;c++)
                    ((float *)b.mData)[(j+k)*b.mNumberChannels+c]=tmp[k];
            }
        }
    });
    if (e || !d->io || AudioDeviceStart(d->sink,d->io)) { vcStop(d); return false; }
    return true;
}

bool vcStart(VCDevice *d, VCStream *s) { return startIO(d,s,false); }
bool vcRendered(VCDevice *d) { return d && d->io && atomic_load(&d->rendered); }

// Fail closed before exposing speech. Verify a very low-level synthetic
// marker through this exact aggregate, without saving any input samples.
bool vcPilot(VCDevice *d) {
    if (!vcHealthy(d) || vcRunning(d)) return false;
    VCStream *s=vcStreamNew();
    if (!s) return false;
    float tone[6400];
    for (int i=0;i<6400;i++) tone[i]=0.00001f*sinf(2*M_PI*1000*i/16000);
    vcAppend(s,tone,6400);
    __block double a=0,b=0;
    __block unsigned index=0;
    AudioDeviceIOProcID reader=NULL;
    OSStatus error=AudioDeviceCreateIOProcIDWithBlock(&reader,d->dev,NULL,
        ^(const AudioTimeStamp *now,const AudioBufferList *in,const AudioTimeStamp *t,AudioBufferList *out,const AudioTimeStamp *o){
        if (!in || !in->mNumberBuffers) return;
        AudioBuffer buf=in->mBuffers[0];
        if (!buf.mData || !buf.mNumberChannels) return;
        for (unsigned j=0;j<buf.mDataByteSize/4;j+=buf.mNumberChannels) {
            double x=((float *)buf.mData)[j],phase=2*M_PI*(index++%48)/48;
            a+=x*cos(phase); b+=x*sin(phase);
        }
    });
    bool ok=false;
    if (!error && reader) {
        if (!AudioDeviceStart(d->dev,reader)) {
            usleep(150000);
            if (startIO(d,s,true)) {
                usleep(530000);
                vcStop(d);
            }
            AudioDeviceStop(d->dev,reader);
        }
        AudioDeviceDestroyIOProcID(d->dev,reader);
        double magnitude=hypot(a,b);
        ok=magnitude>0.055 && magnitude<0.13 && vcPending(s)==0;
    }
    vcStreamFree(s);
    return ok;
}
