# Findings

The measurement log behind the fixes, including the dead ends. Machine: Samsung NP955XED
(Galaxy Book2 Pro), Arch Linux, Omarchy 4.0.0 "Quattro", Hyprland 0.56.2, kernel 7.1.8.

---

## How to identify a dead Fn key without any tools

There is no `wev`, `evtest` or `xev` on a stock Omarchy box, and `sudo` may be gated. You do not
need them. `/dev/input/event*` is readable by the **`input` group**, so a short Python script that
unpacks `struct input_event` by hand tells you everything:

```python
import struct
FMT, SZ = "llHHi", struct.calcsize("llHHi")
fd = open("/dev/input/event2", "rb")
while True:
    _, _, etype, code, value = struct.unpack(FMT, fd.read(SZ))
    if etype == 0x01: print("KEY", code, value)      # EV_KEY
    if etype == 0x05: print("SW ", code, value)      # EV_SW  <- switches
```

Key names come from `/usr/include/linux/input-event-codes.h`, not from memory.

**Better still, you can find out what a keyboard is even capable of emitting without pressing
anything.** `/sys/class/input/eventN/device/capabilities/key` is a bitmap, printed as
little-endian 64-bit words, most significant word first:

```python
bm = open("/sys/class/input/event2/device/capabilities/key").read()
w = [int(x, 16) for x in bm.split()][::-1]      # w[0] is bits 0-63
def has(code): return bool(w[code // 64] >> (code % 64) & 1)
```

That is how F9 was settled in seconds: `has(228)`, `has(229)` and `has(230)` — the three
`KEY_KBDILLUM*` codes — are **all false on this keyboard**. There is no key event to bind,
so no amount of configuration was ever going to work.

Results for this machine:

| Key | Emits | Where |
|---|---|---|
| F1 | `KEY_PROG1` (148) → `XF86Launch1` | AT keyboard |
| F2/F3 | `KEY_BRIGHTNESSDOWN/UP` (224/225) | AT keyboard + Video Bus |
| F4 | `KEY_SWITCHVIDEOMODE` (227) → `XF86Display` | AT keyboard + Video Bus |
| F5 | `KEY_TOUCHPAD_TOGGLE` (530) | AT keyboard |
| F9 | **nothing** | EC-internal |
| F10 | `SW_CAMERA_LENS_COVER` (EV_SW 9) | "Samsung Galaxy Book Camera Lens Cover" |
| F11 | **nothing** | EC-internal |

## Dead ends — do not repeat these

- **"XKB cannot express keycodes above 255."** It can. The compiled keymap on this machine
  defines **273 keycodes above 255, up to 709**. The >255 limitation is in Hyprland's *keybind
  dispatch*, not in XKB. This assumption cost real time.
- **Watching power-profiles-daemon's D-Bus signal for F11.** Measured against `poll(POLLPRI)` on
  sysfs: **DBus 315 ms, sysfs 297 ms** — near identical, so the transport was never the problem.
  ⚠️ **That measurement tested the wrong path.** Triggering with `powerprofilesctl` means ppd
  already knew about a change it made itself; the slow path is an **EC-initiated** change that ppd
  has to *notice*. Watching the kernel attribute removes ppd from the path entirely.
- **`gdbus monitor` piped into a read loop appears to hang.** Writing to a pipe rather than a
  terminal makes it **fully buffered (4 KiB)**, so signal lines sit in libc's buffer. `stdbuf -oL`
  cures it. A real trap for any `cmd | while read` plumbing — but it was *not* the bug above.
- **Repurposing Fn+F10 as a screen lock.** Tempting, given the padlock keycap. Bad idea: the EC
  toggles camera privacy on every press regardless, so locking the screen would block and unblock
  the camera each time.

## sysfs polling mechanics

Attributes the kernel calls `sysfs_notify()` on report readiness as an **exceptional** condition —
the *third* list in `select()`, not the readable one. **The attribute must be read once up front**,
or it starts in the ready state and fires immediately on the first poll.

```python
fd = os.open("/sys/firmware/acpi/platform_profile", os.O_RDONLY)
os.read(fd, 64)                                   # <- required
ready, _, urgent = select.select([], [], [fd], 30)
```

**Not every sysfs attribute supports this.** The LED class does not call `sysfs_notify()` on
`brightness`, so the keyboard backlight can only be sampled. Measured: **zero `POLLPRI` wakeups in
8 seconds** while the value was written every second. And sampling is not free — a read of
`/sys/class/leds/samsung-galaxybook::kbd_backlight/brightness` costs **~740 µs**, because the
driver goes out to ACPI for it. At a 200 ms interval that is ~0.4 % of a core, permanently.

## Environment for a systemd user service that talks to Hyprland

On Omarchy 3.x, the systemd user manager did **not** have `HYPRLAND_INSTANCE_SIGNATURE` — only
`WAYLAND_DISPLAY` and `XDG_CURRENT_DESKTOP` were pushed into the activation environment. Every
`hyprctl` call from a user service failed silently, which is the worst possible failure mode for a
service whose entire job is to make silent keys visible. Hence `ensure_hyprland_env()` in
`orcale-fnkeys`, which discovers the signature from `$XDG_RUNTIME_DIR/hypr/`.

**On Omarchy 4 this is fixed** — uwsm now exports `HYPRLAND_INSTANCE_SIGNATURE`, `OMARCHY_PATH`
and `WAYLAND_DISPLAY` into the systemd user environment. The discovery code is kept as a fallback,
and because it only fills the variable in when *absent*, a Hyprland restart inside one session
would leave it stale. Low risk in practice: the unit is `PartOf=graphical-session.target`.

## What changed in Omarchy 4 "Quattro"

Relevant if you are porting anything from a 3.x setup.

- **`~/.config/hypr` moved from hyprlang `.conf` to Lua.** The migration does not carry personal
  settings across — check `input`, `bindings` and especially `autostart`, which silently lost its
  `exec-once` lines here.
- **SwayOSD and walker were removed as packages.** Every `omarchy-swayosd-client` call became a
  silent no-op. The replacement is `omarchy-osd`, forwarding JSON over Quickshell IPC:
  ```bash
  omarchy-osd -i brightness -p 50
  omarchy-osd -i touchpad -m "Touchpad disabled"
  ```
  ⚠️ **`-p` and `-m` are mutually exclusive in effect** — the progress bar is only drawn when the
  message is empty (`hasProgress = rawValue !== "" && rawMessage === ""`). Icons resolve **by
  name** against a small table; any unrecognised string is rendered verbatim, which is how raw
  Nerd Font glyphs work.
- **Feature toggles moved from `*.conf` to `*.lua`** in
  `~/.local/state/omarchy/toggles/hypr/`, and the directory is walked with a `require`. A stale
  `.conf` left there is silently ignored.
- **Device state is applied with `hyprctl eval`** now:
  `hyprctl eval 'hl.device({ name = "…", enabled = false })'`.
- **Idle moved out of `hypridle.conf` into `~/.config/omarchy/shell.json`** (`idle.screensaver`,
  `idle.lock`, in seconds). hypridle no longer runs.
- ⚠️ **The legacy `hyprctl dispatch` syntax is a hard error in Lua mode.**
  `hyprctl dispatch workspace 2` returns `')' expected near '2'`. Use
  `hyprctl dispatch 'hl.dsp.focus({ workspace = "2" })'`.

## Upstream bug worth knowing about

**Omarchy's touchpad toggle disables only one node of a multi-node touchpad.**
`omarchy-toggle-input-device` resolves the device through `omarchy-hw-touchpad`, which selects
with `test("touchpad|trackpad"; "i")` and returns the first match. On hardware that presents a
separate `Mouse` node — this Samsung, and Dell XPS haptic pads are a likely candidate — the second
node stays enabled and keeps driving the cursor.

Reproduce:
```bash
hyprctl devices -j | jq -r '.mice[].name'    # two names sharing a prefix?
omarchy toggle touchpad                       # pointer still works
```

This was true in Omarchy 3.8.4 and is **still true in 4.0.0**, which rewrote the script without
changing how the device is resolved.
