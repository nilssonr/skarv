// Private macOS functions. Apple doesn't document them and can change or remove them in any update.
// Declare them only here, and call them only from SkarvMac/PrivateMacOS.swift.

#pragma once

#include <ApplicationServices/ApplicationServices.h>

// Gives the window number that belongs to an Accessibility window element.
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *windowNumber);

// Desktops and full screen apps are "spaces". Every space has a number.
int CGSMainConnectionID(void);

// The displays, each with its spaces and the one that is showing.
CFArrayRef CGSCopyManagedDisplaySpaces(int connection) CF_RETURNS_RETAINED;

// The spaces that the given windows are on. 7 asks for all kinds of spaces.
CFArrayRef CGSCopySpacesForWindows(int connection, int kinds, CFArrayRef windowNumbers) CF_RETURNS_RETAINED;

// Moves all windows of an app to a space, and opens its new windows there. Space 0 ends that, and the windows stay.
CGError CGSProcessAssignToSpace(int connection, pid_t app, uint64_t space);

// Finds the front window at a point, also of other apps. The three numbers are always 0, 1 and 0.
CGError CGSFindWindowAndOwner(
    int connection, int zero, int one, int otherZero, const CGPoint *point, CGPoint *pointInWindow, CGWindowID *windowNumber,
    int *owner);

// Tells the Dock that a window is being dragged (1) or no longer (2). A dragged window comes along to another desktop.
void CoreDockSendDragWindowMessage(int message, CGWindowID windowNumber);

// The keyboard shortcuts of macOS itself. 118 to 133 are "Switch to Desktop 1" to 16.
bool CGSIsSymbolicHotKeyEnabled(int shortcut);
CGError CGSSetSymbolicHotKeyEnabled(int shortcut, bool enabled);
CGError CGSGetSymbolicHotKeyValue(int shortcut, uint16_t *character, uint16_t *key, uint32_t *modifiers);
