// Declarations of IOKit power-source functions that are exported by IOKit.framework but declared only in
// Apple's private header IOPowerSourcesPrivate.h (see IOKitUser, ps.subproj, on apple-oss-distributions).
// Read-only: these functions return a snapshot of the power sources; nothing is sent to any device.
// Only MacSources/AccessoryPowerSource.swift may import this module (enforced by Scripts/check-package.sh).

#ifndef CIOKITPRIVATE_H
#define CIOKITPRIVATE_H

#include <CoreFoundation/CoreFoundation.h>

/// The power-source type for accessories (AirPods, Beats, other earbuds, some controllers):
/// kIOPSSourceForAccessories in IOPowerSourcesPrivate.h.
static const int CIOKitAccessoryPowerSourceType = 4;

/// Returns a snapshot of the power sources of one type, to be read with the public
/// IOPSCopyPowerSourcesList and IOPSGetPowerSourceDescription. The caller owns the result.
CFTypeRef _Nullable IOPSCopyPowerSourcesByType(int type) CF_RETURNS_RETAINED;

#endif
