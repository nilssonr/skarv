// Private macOS functions. Apple doesn't document them and can change or remove them in any update.
// Declare them only here, and call them only from SkarvMac/PrivateMacOS.swift.

#pragma once

#include <ApplicationServices/ApplicationServices.h>

// Gives the window number that belongs to an Accessibility window element.
AXError _AXUIElementGetWindow(AXUIElementRef element, CGWindowID *windowNumber);
