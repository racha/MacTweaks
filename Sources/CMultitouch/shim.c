#include "CMultitouch.h"

#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>

_Static_assert(sizeof(CMTTouch) == 96, "MTTouch size");
_Static_assert(_Alignof(CMTTouch) == 8, "MTTouch alignment");
_Static_assert(offsetof(CMTTouch, frame) == 0, "frame");
_Static_assert(offsetof(CMTTouch, timestamp) == 8, "timestamp");
_Static_assert(offsetof(CMTTouch, identifier) == 16, "identifier");
_Static_assert(offsetof(CMTTouch, state) == 20, "state");
_Static_assert(offsetof(CMTTouch, x) == 32, "x");
_Static_assert(offsetof(CMTTouch, y) == 36, "y");
_Static_assert(offsetof(CMTTouch, velocityX) == 40, "velocityX");
_Static_assert(offsetof(CMTTouch, velocityY) == 44, "velocityY");
_Static_assert(offsetof(CMTTouch, size) == 48, "size");
_Static_assert(offsetof(CMTTouch, angle) == 56, "angle");
_Static_assert(offsetof(CMTTouch, absoluteX) == 68, "absoluteX");
_Static_assert(offsetof(CMTTouch, density) == 92, "density");

#define FRAMEWORK "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

static CFArrayRef (*createList)(void);
static int32_t (*getDeviceID)(CMTDeviceRef, uint64_t *);
static bool (*isBuiltIn)(CMTDeviceRef);
static int32_t (*getSurfaceSize)(CMTDeviceRef, int32_t *, int32_t *);
static void (*registerCallback)(CMTDeviceRef, CMTFrameCallback);
static void (*unregisterCallback)(CMTDeviceRef, CMTFrameCallback);
static int32_t (*start)(CMTDeviceRef, int32_t);
static int32_t (*stop)(CMTDeviceRef);

static bool (*supportsActuation)(CMTDeviceRef);
static CFTypeRef (*createActuator)(uint64_t);
static int32_t (*openActuator)(CFTypeRef);
static int32_t (*closeActuator)(CFTypeRef);
static int32_t (*actuate)(CFTypeRef, int32_t, uint32_t, float, float);

static bool available;
static bool actuationAvailable;

static void load(void) {
	void *handle = dlopen(FRAMEWORK, RTLD_LAZY);
	if (!handle) return;

	createList = dlsym(handle, "MTDeviceCreateList");
	getDeviceID = dlsym(handle, "MTDeviceGetDeviceID");
	isBuiltIn = dlsym(handle, "MTDeviceIsBuiltIn");
	getSurfaceSize = dlsym(handle, "MTDeviceGetSensorSurfaceDimensions");
	registerCallback = dlsym(handle, "MTRegisterContactFrameCallback");
	unregisterCallback = dlsym(handle, "MTUnregisterContactFrameCallback");
	start = dlsym(handle, "MTDeviceStart");
	stop = dlsym(handle, "MTDeviceStop");
	available = createList && getDeviceID && isBuiltIn && getSurfaceSize && registerCallback && unregisterCallback && start && stop;

	supportsActuation = dlsym(handle, "MTDeviceSupportsActuation");
	createActuator = dlsym(handle, "MTActuatorCreateFromDeviceID");
	openActuator = dlsym(handle, "MTActuatorOpen");
	closeActuator = dlsym(handle, "MTActuatorClose");
	actuate = dlsym(handle, "MTActuatorActuate");
	actuationAvailable = supportsActuation && createActuator && openActuator && closeActuator && actuate;
}

static void loadOnce(void) {
	static pthread_once_t once = PTHREAD_ONCE_INIT;
	pthread_once(&once, load);
}

bool CMTAvailable(void) {
	loadOnce();
	return available;
}

static bool canActuate(void) {
	loadOnce();
	return actuationAvailable;
}

CFArrayRef CMTCopyDevices(void) { return CMTAvailable() ? createList() : NULL; }

uint64_t CMTDeviceGetID(CMTDeviceRef device) {
	uint64_t identifier = 0;
	if (CMTAvailable()) getDeviceID(device, &identifier);
	return identifier;
}

bool CMTDeviceIsBuiltIn(CMTDeviceRef device) { return CMTAvailable() && isBuiltIn(device); }

bool CMTDeviceGetSurfaceSize(CMTDeviceRef device, int32_t *width, int32_t *height) {
	return CMTAvailable() && getSurfaceSize(device, width, height) == 0 && *width > 0 && *height > 0;
}

void CMTRegisterFrameCallback(CMTDeviceRef device, CMTFrameCallback callback) {
	if (CMTAvailable()) registerCallback(device, callback);
}

void CMTUnregisterFrameCallback(CMTDeviceRef device, CMTFrameCallback callback) {
	if (CMTAvailable()) unregisterCallback(device, callback);
}

bool CMTDeviceStart(CMTDeviceRef device) { return CMTAvailable() && start(device, 0) == 0; }

void CMTDeviceStop(CMTDeviceRef device) {
	if (CMTAvailable()) stop(device);
}

bool CMTDeviceSupportsActuation(CMTDeviceRef device) { return canActuate() && supportsActuation(device); }

CMTActuatorRef CMTActuatorCreate(uint64_t deviceID) { return canActuate() ? createActuator(deviceID) : NULL; }

bool CMTActuatorOpen(CMTActuatorRef actuator) { return canActuate() && openActuator(actuator) == 0; }

void CMTActuatorClose(CMTActuatorRef actuator) {
	if (canActuate()) closeActuator(actuator);
}

bool CMTActuatorActuate(CMTActuatorRef actuator, int32_t actuationID) { return canActuate() && actuate(actuator, actuationID, 0, 0, 0) == 0; }
