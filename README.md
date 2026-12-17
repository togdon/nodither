# nodither

Command-line toggle for temporal dithering on **external displays only** on Apple silicon Macs.
No menu bar app needed. It uses the same I/O Registry property that
[Stillcolor](https://github.com/aiaf/Stillcolor) sets (`enableDither` on `IOMobileFramebufferAP`
services).

## Build

Requires the Xcode Command Line Tools.

```sh
swiftc -O nodither.swift -o ~/bin/nodither
```

## Usage

```sh
nodither          # status (read-only, the default)
nodither off      # disable dithering on external displays
nodither on       # re-enable dithering on external displays
```

The built-in display is never modified. `status` prints one line per display pipe:

```text
IOMobileFramebufferShim  external  idle  enableDither=No
IOMobileFramebufferShim  external  live 2160p  enableDither=No
IOMobileFramebufferShim  built-in  live 1964p  enableDither=Yes
```

* `external` / `built-in`: a pipe with no `external` registry key is treated as built-in.
* `live` / `idle`: whether a display is attached. The Mac exposes several external pipes even
  with nothing plugged in, so most will read `idle`.

## Caveats

* The setting resets on reboot. Run `nodither off` again after logging in.
* Dithering stayed off across an unplug/replug of one monitor. Sleep/wake and reboot are
  untested.
* Uses undocumented driver properties, so a macOS update could break it.
* `live` is inferred from `NormalModeActive` plus `DisplayHeight`, observed on a single
  M4 Max MacBook Pro running macOS 27.3. It may not hold on other hardware.
