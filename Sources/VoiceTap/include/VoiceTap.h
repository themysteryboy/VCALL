#pragma once
#include <stdbool.h>
#include <stdint.h>
typedef struct VCStream VCStream;
typedef struct VCDevice VCDevice;
VCStream *vcStreamNew(void);
void vcStreamFree(VCStream *);
bool vcAppend(VCStream *, const float *, uint32_t);
uint32_t vcPending(VCStream *);
void vcRender(VCStream *, float *, uint32_t);
VCDevice *vcOpen(void);
void vcClose(VCDevice *);
uint32_t vcDeviceID(VCDevice *);
bool vcRunning(VCDevice *);
bool vcHealthy(VCDevice *);
bool vcStart(VCDevice *, VCStream *);
bool vcRendered(VCDevice *);
void vcStop(VCDevice *);
// Only reads our own tap-only aggregate. Never opens the hardware microphone.
bool vcPilot(VCDevice *);
