# galaxybook2-omarchy

**Four Fn keys that do nothing, a screen no brightness control can dim, and a touchpad that only
half-turns-off — on a Samsung Galaxy Book2 Pro running Omarchy 4 / Hyprland. This fixes all of them.**

Four symptoms, **four unrelated causes**, and only one of them is a missing keybinding. That is
the interesting part, and it is why this repo exists rather than a config snippet.

---

## Is this your problem?

| Symptom | You have this if… |
|---|---|
| **Fn+F1 does nothing** | the gear keycap is dead in every app |
| **Fn+F4 does nothing** | the screen/projector keycap is dead |
| **Fn+F5 does nothing** | the touchpad toggle appears to run but the pointer keeps moving |
| **Brightness keys do nothing** | the OSD slides but the screen does not change, at all, ever |
| **Fn+F9/F10/F11 work silently** | the action happens but nothing tells you it did |

Quick check for the brightness one — run it and watch the screen:

```bash
brightnessctl -d intel_backlight set 25%
cat /sys/class/backlight/intel_backlight/actual_brightness
```

If `actual_brightness` **changed** and the screen **didn't**, you have an AMOLED panel and no
software on earth is going to dim it through that interface. See below.

## What's actually wrong

### Fn+F1 and Fn+F4 — genuinely just unbound

`KEY_PROG1` (evdev **148**, `XF86Launch1`) and `KEY_SWITCHVIDEOMODE` (evdev **227**,
`XF86Display`). Ordinary bindable keycodes that Omarchy ships no binding for. Nothing is broken;
there was simply nothing there. F1 gets the setup menu, F4 gets a display switcher (included).

### The brightness keys — an OLED has no backlight to dim

The panel is a Samsung **ATNA56YX02-1**, which is AMOLED. `intel_backlight` is a **PWM**
interface: it varies the duty cycle of a lamp behind an LCD. **An AMOLED has no lamp.** The
register accepts the write, `actual_brightness` reads the value back off the hardware, and the
picture never changes. Measured: `65535 → 16384`, no visible change whatsoever.

That single test rules out keybindings, the OSD, `brightnessctl`, the `video` group, sysfs
permissions and `bl_power` all at once.

On an OLED, **lowering the gamma ramp is genuine dimming** — each pixel emits less light and
draws less power. It is not a grey overlay. `orcale-brightness` does that via `hyprsunset`,
reusing the stock OSD so it is indistinguishable from working hardware brightness.

> The real fix is to make i915 drive brightness over the eDP AUX channel instead of PWM —
> kernel parameter `i915.enable_dpcd_backlight=1` (then try `3`, then `2`). That needs a
> bootloader change and a reboot. This is the userspace route, which needs neither.

### Fn+F5 — two independent bugs, stacked

**1. Omarchy only disables half the touchpad.** This device presents **two input nodes** from one
physical pad:

```
ZNT0001:00 14E5:650E Touchpad   absolute  -> …-touchpad
ZNT0001:00 14E5:650E Mouse      relative  -> …-mouse
```

Omarchy resolves the device with `omarchy-hw-touchpad`, which matches only
`/touchpad|trackpad/i` — so the **Mouse node stays live and keeps driving the cursor.** The
toggle looks completely dead even when it runs perfectly. Still true in Omarchy 4, which
rewrote this path into `omarchy-toggle-input-device` without changing how the device is found.

**2. The keybind cannot fire.** Only visible once bug 1 is fixed, because until then a working
bind looks identical to a broken one. `KEY_TOUCHPAD_TOGGLE` is evdev **530**, and Hyprland does
not dispatch keybinds for keycodes above 255. The keysym *is* in the keymap —
`xkbcli compile-keymap --layout gb | grep 'key <I538>'` finds it — and Omarchy's bind is written
correctly. It simply never fires.

So `orcale-fnkeys` reads the key **straight off evdev**, below the compositor entirely, and the
stock binds are unbound and deliberately **not replaced**: if a future Hyprland fixes >255
dispatch, a bind would fire alongside the service and the two toggles would cancel out.

### Fn+F9, F10, F11 — nothing to bind, only something to announce

All three are handled **inside the embedded controller** and emit no key event at all.

| Key | What it does | How it is visible to software |
|---|---|---|
| **F9** | cycles the keyboard backlight | the `kbd_backlight` LED value changes — **no `KEY_KBDILLUM*` code exists on this keyboard at all** |
| **F10** | camera privacy (not a screen lock, despite the keycap) | `SW_CAMERA_LENS_COVER`, which libinput never exposes to compositors |
| **F11** | cycles the ACPI platform profile | `/sys/firmware/acpi/platform_profile` changes |

None of them was ever broken. They were invisible. `orcale-fnkeys` watches evdev and sysfs and
raises the Omarchy OSD.

> **F11 is watched with `poll(POLLPRI)` on the sysfs attribute, not via power-profiles-daemon's
> D-Bus signal.** The D-Bus version lagged badly. Both fire in ~300 ms for a change made *in
> software* — so the transport was never the problem; ppd is just slow to notice a change it did
> not make itself. Watching the kernel attribute removes that daemon from the path, and reports
> all four profiles (`low-power quiet balanced performance`) instead of ppd's three.

> **F9 cannot be done that way.** The LED class never calls `sysfs_notify()`, so its `brightness`
> attribute supports no `poll()` at all — measured: zero `POLLPRI` wakeups in 8 seconds while the
> value was being written every second. It can only be sampled, and a read costs **~740 µs**
> because the `samsung-galaxybook` driver goes out to ACPI for it. So F9's OSD needs
> a separate service that already reads that value every second and gets the change detection
> for free; it is not part of this repo.

## How it fits

```mermaid
flowchart LR
  subgraph Kernel["Kernel and firmware"]
    evdev["/dev/input/event*<br/>Fn+F1, F4, F5, F10"]
    sysfs["sysfs<br/>platform_profile, kbd_backlight"]
  end
  subgraph Fixes["This repo (user space, no root)"]
    fn["bin/orcale-fnkeys<br/>systemd user service"]
    br["bin/orcale-brightness"]
    tp["bin/orcale-toggle-touchpad"]
    disp["plugins/jamie.displays<br/>Fn+F4 switcher (QML)"]
    bind["hypr/*.lua<br/>keybinds you merge"]
  end
  subgraph Omarchy["Omarchy 4 / Hyprland"]
    osd["omarchy-osd"]
    sunset["hyprsunset<br/>gamma"]
    hypr["Hyprland"]
  end
  evdev --> fn
  sysfs --> fn
  fn -- "F5" --> tp
  fn -- "announce" --> osd
  bind -- "brightness keys" --> br
  bind -- "F1, F4" --> disp
  br --> sunset
  br --> osd
  tp --> hypr
```

## Quick start

Prerequisites: a Samsung Galaxy Book2 Pro, Omarchy 4.0+ (Hyprland, `omarchy-osd`), `jq`.

```bash
git clone https://github.com/TopFiend3297401/galaxybook2-omarchy.git
cd galaxybook2-omarchy
./install.sh
```

It installs the scripts, the systemd user service and the `jamie.displays` plugin, then prints
the Hyprland fragments for you to merge. **It does not edit your Hyprland config.**

You must be in the **`input` group** — `orcale-fnkeys` reads `/dev/input/event*` directly, needs
no root, and does nothing at all without it.

## What's in here

| Path | |
|---|---|
| `bin/orcale-fnkeys` | one process, no polling: blocks in `select()` on evdev + the sysfs profile attribute. ~6 MB RSS. |
| `bin/orcale-brightness` | AMOLED gamma dimming via hyprsunset, with persisted level |
| `bin/orcale-toggle-touchpad` | disables **every** node of the physical touchpad |
| `systemd/orcale-fnkeys.service` | user unit, `Nice=10`, idle I/O |
| `plugins/jamie.displays/` | the Fn+F4 display switcher (Quickshell/QML) |
| `hypr/*.lua` | config fragments to merge |
| `docs/FINDINGS.md` | the full measurement log, including the dead ends |

> `orcale` is only a name prefix; the scripts are hardware-generic. Renaming them is safe if you update `bin/orcale-fnkeys`'s `TOGGLE_TOUCHPAD` path
> and the two `hypr/` fragments.

## Companion

Mission Control on a three-finger swipe up — live thumbnails of every workspace, pure QML, no
compositor plugin: **[omarchy-spaces](https://github.com/TopFiend3297401/omarchy-spaces)**.

## Licence

MIT, see [`LICENSE`](LICENSE). No third-party code is vendored.
