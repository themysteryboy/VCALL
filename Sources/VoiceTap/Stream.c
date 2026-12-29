#include "VoiceTap.h"
#include <stdatomic.h>
#include <stdlib.h>
#include <math.h>
#include <string.h>

// Single capture producer and one HAL consumer. One allocation per wake session.
// No locks, allocation, logging or system calls on the rendering thread.
#define SIZE (16000u*14)
struct VCStream {
    _Atomic uint64_t head, tail;
    float samples[SIZE], last, next;
    unsigned phase, quiet;
};
VCStream *vcStreamNew(void) { return calloc(1,sizeof(VCStream)); }
void vcStreamFree(VCStream *s) {
    if (s) { memset_s(s,sizeof(*s),0,sizeof(*s)); free(s); }
}
uint32_t vcPending(VCStream *s) {
    uint64_t h=atomic_load(&s->head);
    return (uint32_t)(atomic_load(&s->tail)-h);
}
bool vcAppend(VCStream *s,const float *x,uint32_t n) {
    uint64_t t=atomic_load(&s->tail);
    if (!x || n>SIZE || t-atomic_load(&s->head)>SIZE-n) return false;
    unsigned begin=t%SIZE;
    unsigned part=n<SIZE-begin ? n : SIZE-begin;
    for (unsigned i=0;i<n;i++) if (!isfinite(x[i])) return false;
    for (unsigned i=0;i<part;i++) s->samples[begin+i]=fminf(1,fmaxf(-1,x[i]));
    for (unsigned i=part;i<n;i++) s->samples[i-part]=fminf(1,fmaxf(-1,x[i]));
    atomic_store(&s->tail,t+n);
    return true;
}
void vcRender(VCStream *s,float *out,uint32_t n) {
    uint64_t h=atomic_load(&s->head),t=atomic_load(&s->tail);
    unsigned budget=8192;
    for (unsigned i=0;i<n;i++) {
        if (!s->phase) {
            // Preserve at least 650 ms of a pause. Only fast-forward very quiet
            // samples, never speed up speech. Retain 80 ms of scheduling slack.
            while (budget && t-h>1280 && s->quiet>=10400 && fabsf(s->samples[h%SIZE])<0.002f) {
                s->samples[h++%SIZE]=0;
                budget--;
            }
            if (h==t) {
                memset(out+i,0,(n-i)*sizeof(float));
                s->last=0;
                break;
            }
            s->next=s->samples[h%SIZE];
            s->samples[h++%SIZE]=0;
            s->quiet=fabsf(s->next)<0.002f ? (s->quiet<10400?s->quiet+1:10400) : 0;
        }
        if (!s->phase && n-i>=3) {
            float x=s->last,y=s->next;
            out[i]=(x+x+y)/3.f;
            out[i+1]=(x+(y+y))/3.f;
            out[i+2]=y;
            i+=2;
            s->last=y;
            continue;
        }
        s->phase++;
        out[i]=(s->last*(3-s->phase)+s->next*s->phase)/3.f;
        if (s->phase==3) { s->last=s->next; s->phase=0; }
    }
    atomic_store(&s->head,h);
}
