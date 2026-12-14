#include "MultitouchBridge.h"
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>
#include <string.h>

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    MTVector normalized;
    float size;
    int32_t zero1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absoluteVector;
    int32_t zero2[2];
    float density;
} MTTouch;

_Static_assert(sizeof(MTTouch) == 96, "MTTouch struct size must be 96 bytes on 64-bit macOS");

typedef void *MTDeviceRef;
typedef int (*MTContactCallbackFunction)(MTDeviceRef device, MTTouch *data, int nFingers, double timestamp, int frame);

typedef CFArrayRef (*MTDeviceCreateListFn)(void);
typedef MTDeviceRef (*MTDeviceCreateDefaultFn)(void);
typedef void (*MTRegisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFunction);
typedef void (*MTUnregisterContactFrameCallbackFn)(MTDeviceRef, MTContactCallbackFunction);
typedef void (*MTDeviceStartFn)(MTDeviceRef, int);
typedef void (*MTDeviceStopFn)(MTDeviceRef);

static void *g_mtHandle = NULL;
static MTDeviceCreateListFn g_MTDeviceCreateList = NULL;
static MTDeviceCreateDefaultFn g_MTDeviceCreateDefault = NULL;
static MTRegisterContactFrameCallbackFn g_MTRegisterCallback = NULL;
static MTUnregisterContactFrameCallbackFn g_MTUnregisterCallback = NULL;
static MTDeviceStartFn g_MTDeviceStart = NULL;
static MTDeviceStopFn g_MTDeviceStop = NULL;

#define MAX_MT_DEVICES 16
static MTDeviceRef g_devices[MAX_MT_DEVICES];
static int32_t g_deviceCount = 0;
static MTFrameCallback g_userCallback = NULL;

static bool load_multitouch_framework(void) {
    if (g_mtHandle != NULL) {
        return true;
    }
    g_mtHandle = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!g_mtHandle) {
        return false;
    }
    g_MTDeviceCreateList = (MTDeviceCreateListFn)dlsym(g_mtHandle, "MTDeviceCreateList");
    g_MTDeviceCreateDefault = (MTDeviceCreateDefaultFn)dlsym(g_mtHandle, "MTDeviceCreateDefault");
    g_MTRegisterCallback = (MTRegisterContactFrameCallbackFn)dlsym(g_mtHandle, "MTRegisterContactFrameCallback");
    g_MTUnregisterCallback = (MTUnregisterContactFrameCallbackFn)dlsym(g_mtHandle, "MTUnregisterContactFrameCallback");
    g_MTDeviceStart = (MTDeviceStartFn)dlsym(g_mtHandle, "MTDeviceStart");
    g_MTDeviceStop = (MTDeviceStopFn)dlsym(g_mtHandle, "MTDeviceStop");

    return (g_MTRegisterCallback != NULL && g_MTDeviceStart != NULL && (g_MTDeviceCreateList != NULL || g_MTDeviceCreateDefault != NULL));
}

static int internal_contact_callback(MTDeviceRef device, MTTouch *data, int nFingers, double timestamp, int frame) {
    (void)device;
    (void)frame;

    MTFrameCallback cb = g_userCallback;
    if (!cb) {
        return 0;
    }

    int32_t count = nFingers;
    if (count < 0) count = 0;
    if (count > 32) count = 32;

    MTSimpleTouch buffer[32];
    for (int32_t i = 0; i < count; i++) {
        buffer[i].identifier = data[i].identifier;
        buffer[i].state = data[i].state;
        buffer[i].x = data[i].normalized.position.x;
        buffer[i].y = data[i].normalized.position.y;
        buffer[i].velX = data[i].normalized.velocity.x;
        buffer[i].velY = data[i].normalized.velocity.y;
        buffer[i].size = data[i].size;
    }

    cb(buffer, count, timestamp);
    return 0;
}

void mt_stop_monitoring(void) {
    g_userCallback = NULL;
    for (int32_t i = 0; i < g_deviceCount; i++) {
        MTDeviceRef dev = g_devices[i];
        if (dev) {
            if (g_MTUnregisterCallback) {
                g_MTUnregisterCallback(dev, internal_contact_callback);
            }
            if (g_MTDeviceStop) {
                g_MTDeviceStop(dev);
            }
            CFRelease(dev);
            g_devices[i] = NULL;
        }
    }
    g_deviceCount = 0;
}

int32_t mt_start_monitoring(MTFrameCallback callback) {
    mt_stop_monitoring();

    if (!load_multitouch_framework()) {
        return -1;
    }

    g_userCallback = callback;

    if (g_MTDeviceCreateList) {
        CFArrayRef list = g_MTDeviceCreateList();
        if (list) {
            CFIndex count = CFArrayGetCount(list);
            for (CFIndex i = 0; i < count && g_deviceCount < MAX_MT_DEVICES; i++) {
                MTDeviceRef dev = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
                if (dev) {
                    CFRetain(dev);
                    g_devices[g_deviceCount++] = dev;
                    g_MTRegisterCallback(dev, internal_contact_callback);
                    g_MTDeviceStart(dev, 0);
                }
            }
            CFRelease(list);
        }
    }

    if (g_deviceCount == 0 && g_MTDeviceCreateDefault) {
        MTDeviceRef dev = g_MTDeviceCreateDefault();
        if (dev) {
            g_devices[g_deviceCount++] = dev;
            g_MTRegisterCallback(dev, internal_contact_callback);
            g_MTDeviceStart(dev, 0);
        }
    }

    return g_deviceCount;
}

int32_t mt_device_count(void) {
    return g_deviceCount;
}
