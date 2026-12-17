// Toggle temporal dithering on external displays only.
// Same IOKit mechanism as Stillcolor (github.com/aiaf/Stillcolor); setting is lost on reboot.
import Foundation
import IOKit

let usage = "usage: nodither [status|off|on]   (default: status; off = disable dithering, on = re-enable; external displays only)"

func prop(_ key: String, _ svc: io_service_t) -> CFTypeRef? {
    IORegistryEntryCreateCFProperty(svc, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

func isExternal(_ svc: io_service_t) -> Bool {
    // A missing "external" key means built-in.
    guard let v = prop("external", svc) else { return false }
    if CFGetTypeID(v) == CFBooleanGetTypeID() { return CFBooleanGetValue((v as! CFBoolean)) }
    if let n = v as? NSNumber { return n.boolValue }
    return false
}

func ditherState(_ svc: io_service_t) -> String {
    guard let v = prop("enableDither", svc), CFGetTypeID(v) == CFBooleanGetTypeID() else { return "n/a" }
    return CFBooleanGetValue((v as! CFBoolean)) ? "Yes" : "No"
}

// Observed on M4 Max: attached pipes have NormalModeActive=Yes and a DisplayHeight.
// After an unplug NormalModeActive lingers but DisplayHeight goes away, so require both.
func isLive(_ svc: io_service_t) -> Bool {
    guard prop("DisplayHeight", svc) != nil else { return false }
    guard let v = prop("NormalModeActive", svc), CFGetTypeID(v) == CFBooleanGetTypeID() else { return false }
    return CFBooleanGetValue((v as! CFBoolean))
}

func nativeHeight(_ svc: io_service_t) -> String {
    guard let n = prop("DisplayHeight", svc) as? NSNumber else { return "-" }
    return "\(n.intValue)p"
}

let mode = CommandLine.arguments.dropFirst().first ?? "status"
guard ["status", "off", "on"].contains(mode) else {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
}

var iterator = io_iterator_t()
guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferAP"), &iterator) == KERN_SUCCESS else {
    FileHandle.standardError.write(Data("nodither: no IOMobileFramebufferAP services found\n".utf8))
    exit(1)
}
defer { IOObjectRelease(iterator) }

var failures = 0
var externals = 0
while case let svc = IOIteratorNext(iterator), svc != IO_OBJECT_NULL {
    defer { IOObjectRelease(svc) }
    var name = [CChar](repeating: 0, count: MemoryLayout<io_name_t>.size)
    IORegistryEntryGetName(svc, &name)
    let external = isExternal(svc)
    if external { externals += 1 }

    var note = ""
    if external && mode != "status" {
        let want: CFBoolean = (mode == "on") ? kCFBooleanTrue : kCFBooleanFalse
        let ret = IORegistryEntrySetCFProperty(svc, "enableDither" as CFString, want)
        if ret != KERN_SUCCESS {
            failures += 1
            note = "  set failed: \(String(cString: mach_error_string(ret)))"
        }
    }
    let live = isLive(svc) ? "live \(nativeHeight(svc))" : "idle"
    print("\(String(cString: name))  \(external ? "external" : "built-in")  \(live)  enableDither=\(ditherState(svc))\(note)")
}

if externals == 0 { print("nodither: no external displays found") }
exit(failures == 0 ? 0 : 1)
