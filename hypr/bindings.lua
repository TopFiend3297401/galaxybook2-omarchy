-- Example ~/.config/hypr/bindings.lua fragment for a Samsung Galaxy Book2 Pro
-- on Omarchy 4. Merge these into your own file; do not replace it wholesale.

local home = os.getenv("HOME")

-- Fn+F1 -- the gear keycap. Emits KEY_PROG1 (evdev 148) / XF86Launch1.
-- Omarchy binds nothing to it, which is why it appears dead.
-- Route `setup`, not the bare root menu: a gear keycap promises settings.
o.bind("XF86Launch1", "Omarchy setup menu", "omarchy menu toggle setup", { locked = true })

-- Fn+F4 -- the screen/projector keycap. Emits KEY_SWITCHVIDEOMODE (evdev 227)
-- / XF86Display. Also unbound by default. Opens the jamie.displays panel that
-- ships in this repository under plugins/.
o.bind("XF86Display", "Displays",
  "omarchy-shell shell toggle jamie.displays '{}'", { locked = true })

-- Display brightness -- gamma, not backlight.
--
-- The AMOLED panel ignores the intel_backlight PWM interface completely: the
-- kernel accepts the writes and the screen does not change. orcale-brightness
-- lowers the gamma ramp via hyprsunset instead, which on an OLED is real
-- dimming. See docs/FINDINGS.md.
--
-- All SIX stock binds are replaced: Omarchy ships plain, SHIFT (max/min) and
-- ALT (1% precise) variants.
local brightness = home .. "/.local/bin/orcale-brightness"

for _, keys in ipairs({
  "XF86MonBrightnessUp", "XF86MonBrightnessDown",
  "SHIFT + XF86MonBrightnessUp", "SHIFT + XF86MonBrightnessDown",
  "ALT + XF86MonBrightnessUp", "ALT + XF86MonBrightnessDown",
}) do
  hl.unbind(keys)
end

o.bind("XF86MonBrightnessUp",           "Brightness up",            brightness .. " +5%",  { locked = true, repeating = true })
o.bind("XF86MonBrightnessDown",         "Brightness down",          brightness .. " 5%-",  { locked = true, repeating = true })
o.bind("SHIFT + XF86MonBrightnessUp",   "Brightness maximum",       brightness .. " 100%", { locked = true })
o.bind("SHIFT + XF86MonBrightnessDown", "Brightness minimum",       brightness .. " 10%",  { locked = true })
o.bind("ALT + XF86MonBrightnessUp",     "Brightness up precise",    brightness .. " +1%",  { locked = true, repeating = true })
o.bind("ALT + XF86MonBrightnessDown",   "Brightness down precise",  brightness .. " 1%-",  { locked = true, repeating = true })

-- Fn+F5 -- touchpad toggle. Handled OUTSIDE Hyprland, deliberately.
--
-- KEY_TOUCHPAD_TOGGLE is evdev code 530, and Hyprland does not dispatch
-- keybinds for keycodes above 255. The keysym IS in the keymap and Omarchy's
-- bind is written correctly -- it simply cannot fire. orcale-fnkeys.service
-- reads the key straight off evdev instead.
--
-- Do NOT re-add a bind here: if a future Hyprland fixes >255 dispatch, it would
-- fire alongside the service and the two toggles would cancel each other out.
hl.unbind("XF86TouchpadToggle")
hl.unbind("XF86TouchpadOn")
hl.unbind("XF86TouchpadOff")

-- Fn+F9, F10 and F11 are deliberately NOT bound. All three are handled inside
-- the EC and emit no key event at all, so there is nothing to bind -- only
-- something to announce. See docs/FINDINGS.md.
