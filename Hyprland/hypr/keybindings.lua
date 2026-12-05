-- Keybindings (loaded by hyprland.lua)
-- See https://wiki.hypr.land/configuring/core/binds/

-- Programs the binds launch

-- Terminal, file manager, browser and calendar are the ones set in default-apps.conf
-- (scripts/default-app.sh reads it on every keypress; the terminal opens in the
-- same folder as the focused terminal)
local defaultApp  = "~/.config/hypr/scripts/default-app.sh "
local terminal    = defaultApp .. "terminal"
local fileManager = defaultApp .. "filemanager"
local webBrowser  = defaultApp .. "browser"
local calendar    = defaultApp .. "calendar"
local shellMenu   = "qs ipc call menu"          -- the Quickshell bar's menus (~/.config/quickshell)
local menu        = shellMenu .. " toggle launcher" -- app launcher
local screenshot  = [[grim -g "$(slurp)" - | swappy -f -]] -- select a region, then annotate/save in swappy
local locker      = "pidof hyprlock || hyprlock"
local logout      = "hyprshutdown"   -- closes apps gracefully, then exits Hyprland
local wallpaper   = "~/.config/hypr/scripts/wallpaper.sh" -- changes wallpaper + theme colors
local audioMixer  = "hyprpwcenter"   -- PipeWire control center (also the gear in the audio menu)
local chatGPT     = "gtk-launch WebApp-ChatGPT4237.desktop"

local mainMod = "SUPER"

local function key(k) return mainMod .. " + " .. k end

hl.bind(key("Return"), hl.dsp.exec_cmd(terminal))
hl.bind(key("Q"),      hl.dsp.window.close())
hl.bind(key("M"),      hl.dsp.exec_cmd(logout))
hl.bind(key("E"),      hl.dsp.exec_cmd(fileManager))
hl.bind(key("F"),      hl.dsp.exec_cmd(webBrowser))
hl.bind(key("C"),      hl.dsp.exec_cmd(calendar))
hl.bind(key("V"),      hl.dsp.window.float({ action = "toggle" }))
hl.bind(key("space"),  hl.dsp.exec_cmd(menu))
hl.bind(key("P"),      hl.dsp.window.pseudo())         -- dwindle
hl.bind(key("J"),      hl.dsp.layout("togglesplit"))   -- dwindle
hl.bind(key("L"),      hl.dsp.exec_cmd(locker))
hl.bind(key("A"),      hl.dsp.exec_cmd(audioMixer))
hl.bind(key("W"),         hl.dsp.exec_cmd(wallpaper .. " next")) -- next wallpaper, recolors everything
hl.bind(key("SHIFT + W"), hl.dsp.exec_cmd(wallpaper .. " pick")) -- choose one in the power menu's picker
hl.bind(key("SHIFT + P"), hl.dsp.exec_cmd(screenshot))
hl.bind(key("X"), hl.dsp.exec_cmd(chatGPT))

-- While a menu or the launcher is open it has the keyboard: Escape closes it (Quickshell
-- handles that itself). The binds keep working, so SUPER+SPACE still toggles the launcher and
-- Print can take a screenshot with the menu in it.

-- Screenshot (region select, then edit in swappy)
hl.bind("Print", hl.dsp.exec_cmd(screenshot))

-- Move focus with mainMod + arrow keys
hl.bind(key("left"),  hl.dsp.focus({ direction = "left" }))
hl.bind(key("right"), hl.dsp.focus({ direction = "right" }))
hl.bind(key("up"),    hl.dsp.focus({ direction = "up" }))
hl.bind(key("down"),  hl.dsp.focus({ direction = "down" }))

-- Move the active window with mainMod + SHIFT + arrow keys
hl.bind(key("SHIFT + left"),  hl.dsp.window.move({ direction = "left" }))
hl.bind(key("SHIFT + right"), hl.dsp.window.move({ direction = "right" }))
hl.bind(key("SHIFT + up"),    hl.dsp.window.move({ direction = "up" }))
hl.bind(key("SHIFT + down"),  hl.dsp.window.move({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9], always on the focused monitor: the workspace is
-- brought here (if the other monitor is showing it, the two monitors swap workspaces)
-- Move active window to a workspace with mainMod + SHIFT + [0-9]
for i = 1, 10 do
    local n = i % 10 -- workspace 10 is on key 0
    hl.bind(key(n),              hl.dsp.focus({ workspace = i, on_current_monitor = true }))
    hl.bind(key("SHIFT + " .. n), hl.dsp.window.move({ workspace = i }))
end

-- Special workspace (scratchpad)
hl.bind(key("S"),         hl.dsp.workspace.toggle_special("magic"))
hl.bind(key("SHIFT + S"), hl.dsp.window.move({ workspace = "special:magic" }))

-- Scroll through existing workspaces with mainMod + scroll
hl.bind(key("mouse_down"), hl.dsp.focus({ workspace = "e+1" }))
hl.bind(key("mouse_up"),   hl.dsp.focus({ workspace = "e-1" }))

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(key("mouse:272"), hl.dsp.window.drag(),   { mouse = true })
hl.bind(key("mouse:273"), hl.dsp.window.resize(), { mouse = true })

-- Volume and brightness, with a dunst progress popup
local volumeOsd = [[VOLUME=$(wpctl get-volume @DEFAULT_AUDIO_SINK@ | awk '{printf "%d", $2*100}') && ]]
               .. [[dunstify -a "Volume" -r 9993 -h int:value:$VOLUME -i /dev/null "Volume: $VOLUME%" -t 2000]]
local brightnessOsd = [[BRIGHTNESS=$(brightnessctl g | awk -v max=$(brightnessctl m) '{printf "%d", ($1/max)*100}') && ]]
                   .. [[dunstify -a "Brightness" -r 9994 -h int:value:$BRIGHTNESS -i /dev/null "Brightness: $BRIGHTNESS%" -t 2000]]
local media = { locked = true, repeating = true }

hl.bind("XF86AudioMute",         hl.dsp.exec_cmd([[wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle && dunstify -a "Volume" -r 9993 -i /dev/null "Mute/Unmute" -t 2000]]), { locked = true })
hl.bind("XF86AudioRaiseVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+ && " .. volumeOsd), media)
hl.bind("XF86AudioLowerVolume",  hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%- && " .. volumeOsd), media)
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightnessctl set +5% && " .. brightnessOsd), media)
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightnessctl set 5%- && " .. brightnessOsd), media)

-- Special keys
hl.bind("XF86FullScreen", hl.dsp.exec_cmd(terminal))
hl.bind("XF86LaunchA",    hl.dsp.exec_cmd(menu)) -- Overview key
for _, k in ipairs({ "XF86ScreenSaver", "XF86Sleep", "XF86Suspend", "XF86Display" }) do
    hl.bind(k, hl.dsp.exec_cmd(locker))
end
