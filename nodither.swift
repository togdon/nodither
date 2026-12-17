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
    guard let v = prop("enableDither", svc) else { return "n/a" }
    if CFGetTypeID(v) == CFBooleanGetTypeID() { return CFBooleanGetValue((v as! CFBoolean)) ? "Yes" : "No" }
    if let n = v as? NSNumber { return n.boolValue ? "Yes" : "No" }
    return "n/a"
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

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data("nodither: \(message)\n".utf8))
    exit(code)
}

let args = Array(CommandLine.arguments.dropFirst())
if args == ["-h"] || args == ["--help"] {
    print(usage)
    exit(0)
}
guard args.count <= 1, ["status", "off", "on"].contains(args.first ?? "status") else {
    FileHandle.standardError.write(Data((usage + "\n").utf8))
    exit(2)
}
let mode = args.first ?? "status"

var iterator = io_iterator_t()
let matchRet = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebufferAP"), &iterator)
guard matchRet == KERN_SUCCESS else {
    fail("service lookup failed: \(String(cString: mach_error_string(matchRet)))", code: 1)
}
defer { IOObjectRelease(iterator) }

var failures = 0
var services = 0
var externals = 0
while case let svc = IOIteratorNext(iterator), svc != IO_OBJECT_NULL {
    defer { IOObjectRelease(svc) }
    services += 1
    var nameBuf = [CChar](repeating: 0, count: MemoryLayout<io_name_t>.size)
    let name = IORegistryEntryGetName(svc, &nameBuf) == KERN_SUCCESS ? String(cString: nameBuf) : "?"
    let external = isExternal(svc)
    if external { externals += 1 }

    var note = ""
    // Idle external pipes are written too, so a monitor plugged in later inherits the setting.
    if external && mode != "status" {
        let want: CFBoolean = (mode == "on") ? kCFBooleanTrue : kCFBooleanFalse
        let ret = IORegistryEntrySetCFProperty(svc, "enableDither" as CFString, want)
        if ret != KERN_SUCCESS {
            failures += 1
            note = "  set failed: \(String(cString: mach_error_string(ret)))"
        } else {
            // An unreadable value can't be verified; only a readable mismatch counts as failure.
            let got = ditherState(svc)
            if got == "n/a" {
                note = "  (could not verify)"
            } else if got != (mode == "on" ? "Yes" : "No") {
                failures += 1
                note = "  set had no effect"
            }
        }
    }
    let live = isLive(svc) ? "live \(nativeHeight(svc))" : "idle"
    print("\(name)  \(external ? "external" : "built-in")  \(live)  enableDither=\(ditherState(svc))\(note)")
}

if services == 0 { fail("no IOMobileFramebufferAP services found (unsupported hardware?)", code: 1) }
if externals == 0 {
    if mode == "status" { print("nodither: no external displays found") }
    else { fail("no external display pipes found; nothing changed", code: 1) }
}
exit(failures == 0 ? 0 : 1)
