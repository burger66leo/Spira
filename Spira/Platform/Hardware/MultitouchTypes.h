#ifndef SPIRA_MULTITOUCH_TYPES_H
#define SPIRA_MULTITOUCH_TYPES_H
#include <stdint.h>
// Binary layout of a MultitouchSupport contact. The framework is loaded at runtime.
typedef struct { float x, y; } SpiraMTPoint;
typedef struct { SpiraMTPoint position, velocity; } SpiraMTVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t pathIndex;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    SpiraMTVector normalized;
    float total;
    float pressure; // cumulative over the lifetime of a contact, not instant force
    float angle, majorAxis, minorAxis;
    float density;
    float absoluteX, absoluteVelocityX, absoluteVelocityY;
    int32_t reserved1, reserved2;
    float zPressure;
} SpiraMTTouch;
_Static_assert(sizeof(SpiraMTTouch) == 96, "Unexpected MultitouchSupport touch layout");
#endif
