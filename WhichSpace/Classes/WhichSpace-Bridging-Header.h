#ifndef WhichSpace_Bridging_Header_h
#define WhichSpace_Bridging_Header_h

#import <Foundation/Foundation.h>
#import <ApplicationServices/ApplicationServices.h>
#include <dlfcn.h>

#import "WindowSpaceMove.h"

// A null target asks about all applications. Resolve the same public
// constants at runtime when building against an SDK older than 27.3.
static inline bool WSCanControlApplication(CFStringRef bundleID) {
    if (__builtin_available(macOS 27.3, *)) {
#if __MAC_OS_X_VERSION_MAX_ALLOWED >= 270300
        CFStringRef option = kAXTrustedCheckOptionTargetBundleIdentifier;
        CFStringRef allApps = kAXTrustedCheckTargetAllApplications;
#else
        CFStringRef const *optionPtr = dlsym(RTLD_DEFAULT, "kAXTrustedCheckOptionTargetBundleIdentifier");
        CFStringRef const *allAppsPtr = dlsym(RTLD_DEFAULT, "kAXTrustedCheckTargetAllApplications");
        if (!optionPtr || !allAppsPtr) return false;
        CFStringRef option = *optionPtr;
        CFStringRef allApps = *allAppsPtr;
#endif
        return AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)@{
            (__bridge NSString *)option: (__bridge NSString *)(bundleID ?: allApps)
        });
    }
    return AXIsProcessTrusted();
}

// Private CoreDock API for triggering Mission Control
int CoreDockSendNotification(CFStringRef notification);

// Private CGS/SLS APIs for getting space information (no public alternative exists)
int _CGSDefaultConnection();
CFArrayRef CGSCopyManagedDisplaySpaces(int conn);
CFStringRef CGSCopyActiveMenuBarDisplayIdentifier(int conn);
CFArrayRef SLSCopySpacesForWindows(int conn, int selector, CFArrayRef windowIDs);

// Private SLS API for a window's own frame, which leaves out the transform
// Mission Control puts on it (CGWindowList includes it)
CGError SLSGetWindowBounds(int conn, CGWindowID window, CGRect *bounds);

// Private SLS API for placing one of this app's own windows. It maps the
// screen to the window, so a window at (x, y) has a translation of (-x, -y).
CGError SLSSetWindowTransform(int conn, CGWindowID window, CGAffineTransform transform);

// Private SLS API for how any window is drawn, from screen to window coordinates
CGError SLSGetCatenatedWindowTransform(int conn, CGWindowID window, CGAffineTransform *transform);

// Private SLS window query APIs for reading per-window state the public
// CGWindowList does not expose (no public alternative exists). Some apps
// keep a closed window alive in the window server, where it still reports
// the Space it was last on; the iterator attributes and tags are the only
// way to tell such a window from a live one on another Space.
CFTypeRef SLSWindowQueryWindows(int conn, CFArrayRef windowIDs, int count);
CFTypeRef SLSWindowQueryResultCopyWindows(CFTypeRef query);
Boolean SLSWindowIteratorAdvance(CFTypeRef iterator);
uint32_t SLSWindowIteratorGetWindowID(CFTypeRef iterator);
uint64_t SLSWindowIteratorGetTags(CFTypeRef iterator);
uint64_t SLSWindowIteratorGetAttributes(CFTypeRef iterator);

// Private AX API for resolving the CGWindowID behind an AX window element
// (no public alternative exists)
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *windowID);

// Private SLS API for push notifications from the WindowServer. The proc is
// invoked on whichever thread receives the datagram, so implementations must
// hop to their own queue before touching shared state.
typedef void (*CGSConnectionNotifyProc)(uint32_t event, void *data, size_t dataLength, void *context, int cid);
CGError SLSRegisterConnectionNotifyProc(int cid, CGSConnectionNotifyProc proc, uint32_t event, void *context);

// Private SLS Space APIs for a Space this app owns, which holds an overlay
// outside the user's Spaces so Mission Control leaves it out of their previews
uint64_t SLSSpaceCreate(int cid, int unknown, CFDictionaryRef options);
CGError SLSSpaceSetAbsoluteLevel(int cid, uint64_t sid, int level);
CGError SLSShowSpaces(int cid, CFArrayRef spaces);
CGError SLSSpaceAddWindowsAndRemoveFromSpaces(int cid, uint64_t sid, CFArrayRef windows, int selector);

// Private CGS symbolic hotkey APIs for classic Space switching. The hotkey
// and modifier types are 32-bit in the private ABI; wider types only work
// by accident of zero-initialization on little-endian machines.
typedef int CGSSymbolicHotKey;
typedef unsigned int CGSModifierFlags;

CGError CGSGetSymbolicHotKeyValue(CGSSymbolicHotKey hotKey, UniChar *outCharCode, CGKeyCode *keyCode, CGSModifierFlags *flags);
Boolean CGSIsSymbolicHotKeyEnabled(CGSSymbolicHotKey hotKey);
CGError CGSSetSymbolicHotKeyEnabled(CGSSymbolicHotKey hotKey, Boolean enabled);

#endif
