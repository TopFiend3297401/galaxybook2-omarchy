-- Example ~/.config/hypr/autostart.lua fragment.
--
-- Re-applies the saved gamma level at login, starting hyprsunset if it is not
-- already running. Without this, every login is full brightness.
o.exec_on_start(os.getenv("HOME") .. "/.local/bin/orcale-brightness restore")
