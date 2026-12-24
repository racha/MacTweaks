#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>

CF_ASSUME_NONNULL_BEGIN

// Binary layout of the private framework's MTTouch on arm64; shim.c asserts the offsets.
typedef struct CMTTouch {
	int32_t frame;
	double timestamp;
	int32_t identifier;
	int32_t state; // 3 = just touching, 4 = touching
	int32_t fingerID;
	int32_t handID;
	float x; // normalised 0...1, origin bottom-left
	float y;
	float velocityX;
	float velocityY;
	float size;
	int32_t unknown1;
	float angle;
	float majorAxis;
	float minorAxis;
	float absoluteX;
	float absoluteY;
	float absoluteVelocityX;
	float absoluteVelocityY;
	int32_t unknown2;
	int32_t unknown3;
	float density;
} CMTTouch;

typedef CFTypeRef CMTDeviceRef;

// Runs on a framework thread. `touches` is only valid during the call: copy it before hopping threads.
typedef int (*CMTFrameCallback)(CMTDeviceRef device, const CMTTouch *_Nullable touches, int count, double timestamp, int frame);

// False when the framework or any symbol is missing. Every function below is then a safe no-op.
bool CMTAvailable(void);

// The caller owns the array and the array retains its devices; Swift releases it, so keep a device referenced while it runs.
CFArrayRef _Nullable CMTCopyDevices(void) CF_RETURNS_RETAINED;

uint64_t CMTDeviceGetID(CMTDeviceRef device);
bool CMTDeviceIsBuiltIn(CMTDeviceRef device);

// Hundredths of a millimetre. False when the size is unknown.
bool CMTDeviceGetSurfaceSize(CMTDeviceRef device, int32_t *width, int32_t *height);

void CMTRegisterFrameCallback(CMTDeviceRef device, CMTFrameCallback callback);
void CMTUnregisterFrameCallback(CMTDeviceRef device, CMTFrameCallback callback);
bool CMTDeviceStart(CMTDeviceRef device);
void CMTDeviceStop(CMTDeviceRef device);

typedef CFTypeRef CMTActuatorRef;

// The trackpad's motor. Its symbols are checked apart from the ones above, so touch works without them.
// When one is missing, these return false or NULL and do nothing.
bool CMTDeviceSupportsActuation(CMTDeviceRef device);
CMTActuatorRef _Nullable CMTActuatorCreate(uint64_t deviceID) CF_RETURNS_RETAINED;
bool CMTActuatorOpen(CMTActuatorRef actuator);
void CMTActuatorClose(CMTActuatorRef actuator);
bool CMTActuatorActuate(CMTActuatorRef actuator, int32_t actuationID);

CF_ASSUME_NONNULL_END

#endif
