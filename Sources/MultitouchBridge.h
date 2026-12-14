#ifndef MULTITOUCH_BRIDGE_H
#define MULTITOUCH_BRIDGE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int32_t identifier;
    int32_t state;
    float x;
    float y;
    float velX;
    float velY;
    float size;
} MTSimpleTouch;

typedef void (*MTFrameCallback)(const MTSimpleTouch *touches, int32_t count, double timestamp);

/// Starts monitoring all available Apple Multitouch devices.
/// Returns the number of devices started, or -1 if MultitouchSupport.framework failed to load.
int32_t mt_start_monitoring(MTFrameCallback callback);

/// Stops monitoring all active Multitouch devices.
void mt_stop_monitoring(void);

/// Returns the number of currently monitored Multitouch devices.
int32_t mt_device_count(void);

#ifdef __cplusplus
}
#endif

#endif /* MULTITOUCH_BRIDGE_H */
