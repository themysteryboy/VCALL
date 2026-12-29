#include "VoiceTap.h"
#include <stdio.h>
#include <time.h>
int main(void) {
    float samples[160], output[480];
    for (int i=0;i<160;i++) samples[i]=(i-80)/128.f;
    for (int n=0;n<7;n++) {
        VCStream *ring=vcStreamNew();
        if (!ring) return 1;
        clock_t start=clock();
        double sum=0;
        for (int j=0;j<60000;j++) {
            if (!vcAppend(ring,samples,160)) return 2;
            vcRender(ring,output,480);
            sum+=output[j%480];
        }
        printf("%.3f %.5f\n",1000.*(clock()-start)/CLOCKS_PER_SEC,sum);
        vcStreamFree(ring);
    }
}
