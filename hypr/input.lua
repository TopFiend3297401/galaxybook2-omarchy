-- Example ~/.config/hypr/input.lua fragment: macOS-style trackpad on Omarchy 4.
-- Merge into your own file.

hl.config({
  input = {
    touchpad = {
      -- Natural (inverse) scrolling -- content follows the fingers.
      -- NOTE the name is backwards from intuition: libinput and Hyprland call
      -- the macOS/inverted behaviour "natural_scroll". Reason from the
      -- behaviour, not the word.
      natural_scroll = true,

      -- Two-finger click for right-click instead of the lower-right corner.
      clickfinger_behavior = true,

      scroll_factor = 0.4,
    },
  },

  gestures = {
    -- Finger travel for a full workspace switch. Default 300; lower is more
    -- sensitive. Note this block is TUNING ONLY -- it no longer creates
    -- gestures, which is what hl.gesture() below is for.
    workspace_swipe_distance = 250,
    workspace_swipe_create_new = false,
  },
})

-- Scroll nicely in the terminal.
o.window("(Alacritty|kitty|foot)", { scroll_touchpad = 1.5 })
o.window("com.mitchellh.ghostty", { scroll_touchpad = 0.2 })

-- macOS-style gestures.
--
-- TRAP: left/right/horizontal all collapse to the SAME axis, so two gestures
-- with the same finger count on that axis is a hard error ("Gesture will be
-- overshadowed by a previous gesture"). Different finger counts are fine --
-- which is what lets us bind 3 and 4 the way macOS does.
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
hl.gesture({ fingers = 4, direction = "horizontal", action = "workspace" })

-- Swipe up = Mission Control, via the companion plugin:
--   https://github.com/TopFiend3297401/omarchy-spaces
local spaces = "omarchy-shell shell toggle jamie.spaces '{}'"
hl.gesture({ fingers = 3, direction = "up",
  action = function() hl.dispatch(hl.dsp.exec_cmd(spaces)) end })
hl.gesture({ fingers = 4, direction = "up",
  action = function() hl.dispatch(hl.dsp.exec_cmd(spaces)) end })
