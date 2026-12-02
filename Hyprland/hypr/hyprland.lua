-- Hyprland config (Lua format, Hyprland >= 0.57)
-- Wiki: https://wiki.hypr.land/configuring/
-- API stubs for your editor's Lua LSP: /usr/share/hypr/stubs/hl.meta.lua


------------------
---- MONITORS ----
------------------

-- Monitors and the workspace -> monitor mapping live in monitors.lua
local monitors = require("monitors")


----------------
---- COLORS ----
----------------

-- colors.lua is generated from the wallpaper by matugen (scripts/wallpaper.sh).
-- Until it exists, the original colors are used.
package.loaded["colors"] = nil   -- re-read it on every reload
local ok, theme = pcall(require, "colors")
if not ok then
    theme = {
        active_border_1 = "rgba(33ccffee)",
        active_border_2 = "rgba(00ff99ee)",
        inactive_border = "rgba(595959aa)",
        shadow          = "rgba(1a1a1aee)",
    }
end


---------------------
---- MY PROGRAMS ----
---------------------

-- Terminal, file manager, browser and calendar are the ones set in default-apps.conf
-- (scripts/default-app.sh reads it on every keypress; the terminal opens in the
-- same folder as the focused terminal)
local defaultApp  = "~/.config/hypr/scripts/default-app.sh "
local terminal    = defaultApp .. "terminal"
local fileManager = defaultApp .. "filemanager"
local webBrowser  = defaultApp .. "browser"
local calendar    = defaultApp .. "calendar"
local ewwMenu     = "~/.config/eww/scripts/menu.sh" -- eww menus (also opened from Waybar)
local menu        = ewwMenu .. " launcher"         -- eww app launcher
local screenshot  = [[grim -g "$(slurp)" - | swappy -f -]] -- select a region, then annotate/save in swappy
local locker      = "pidof hyprlock || hyprlock"
local logout      = "hyprshutdown"   -- closes apps gracefully, then exits Hyprland
local wallpaper   = "~/.config/hypr/scripts/wallpaper.sh" -- changes wallpaper + theme colors
local audioMixer  = "hyprpwcenter"   -- PipeWire control center (also the gear in the eww audio menu)


-------------------
---- AUTOSTART ----
-------------------

-- See https://wiki.hypr.land/configuring/core/autostart/
hl.on("hyprland.start", function()
    -- Hypr ecosystem
    hl.exec_cmd(wallpaper .. " restore") -- starts hyprpaper with the last wallpaper
    hl.exec_cmd("~/.config/hypr/scripts/default-apps.sh") -- default apps from default-apps.conf
    hl.exec_cmd("hypridle")
    hl.exec_cmd("systemctl --user start hyprpolkitagent")
    -- Keyring (Secret Service) for Evolution/GNOME Calendar logins, NetworkManager, etc.: hands the
    -- KWallet daemon PAM started at login (unlocked with the login password) to this session,
    -- as Plasma does. Without it nothing provides org.freedesktop.secrets.
    hl.exec_cmd("/usr/libexec/pam_kwallet_init || /usr/lib/pam_kwallet_init") -- Fedora || Arch

    -- GTK settings
    hl.exec_cmd('gsettings set org.gnome.desktop.wm.preferences button-layout ""')
    hl.exec_cmd("gsettings set org.gnome.desktop.interface color-scheme prefer-dark")
    hl.exec_cmd("gsettings set org.gnome.desktop.interface icon-theme Papirus-Dark")
    -- GTK3 only ships "Adwaita"; its dark variant comes from prefer-dark (gtk-3.0/settings.ini).
    -- "Adwaita-dark" is not a real theme here, and GTK falls back to the light one.
    hl.exec_cmd("gsettings set org.gnome.desktop.interface gtk-theme Adwaita")

    -- Make the main monitor primary for XWayland apps
    hl.exec_cmd("xrandr --output " .. monitors.primary .. " --primary")

    -- Bar, notifications and tray apps (no Hypr-ecosystem equivalents)
    hl.exec_cmd("waybar")
    hl.exec_cmd("eww daemon") -- menus opened from Waybar (~/.config/eww), ready before the first click
    hl.exec_cmd("~/.config/eww/scripts/brightness.py refresh") -- finds the screens (ddcutil is slow)
    hl.exec_cmd("dunst")
    hl.exec_cmd("wl-clipboard-history -t")
    -- Network and Bluetooth are managed from the eww menus (no nm-applet / blueman-applet)
    hl.exec_cmd("kdeconnect-indicator")
end)


-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/
-- The display manager starts Hyprland with PATH=/usr/local/bin:/usr/bin, but eww (and other
-- programs built by hand) live in ~/.local/bin: without this, autostart, Waybar and the binds
-- can't find them.
do
    local home, path = os.getenv("HOME"), os.getenv("PATH") or "/usr/local/bin:/usr/bin"
    if home and not (":" .. path .. ":"):find(":" .. home .. "/.local/bin:", 1, true) then
        hl.env("PATH", home .. "/.local/bin:" .. path)
    end
end
hl.env("QT_QPA_PLATFORMTHEME", "hyprqt6engine") -- Qt theming, see hyprqt6engine.conf
hl.env("GDK_BACKEND", "wayland,x11,*")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")


-----------------------
---- LOOK AND FEEL ----
-----------------------

-- See https://wiki.hypr.land/configuring/core/config-options/
hl.config({
    general = {
        gaps_in  = 6,
        gaps_out = { top = 5, right = 4, bottom = 0, left = 4 },

        border_size = 4,

        col = {
            active_border   = { colors = { theme.active_border_1, theme.active_border_2 }, angle = 45 },
            inactive_border = theme.inactive_border,
        },

        -- Resize windows by clicking and dragging on borders and gaps
        resize_on_border        = true,
        extend_border_grab_area = 100,

        -- See https://wiki.hypr.land/configuring/extra/tearing/ before turning this on
        allow_tearing = false,

        layout = "dwindle",
    },

    decoration = {
        rounding = 10,

        active_opacity   = 1.0,
        inactive_opacity = 0.80,

        shadow = {
            enabled      = true,
            range        = 10,
            render_power = 4,
            color        = theme.shadow,
        },

        blur = {
            enabled  = true,
            size     = 5,   -- stronger blur so translucent hyprtoolkit apps stay readable
            passes   = 2,
            vibrancy = 0.1696,
        },
    },

    animations = {
        enabled = true,
    },

    dwindle = {
        preserve_split = true,
    },

    master = {
        new_status = "master",
    },

    misc = {
        force_default_wallpaper = 0,
        disable_hyprland_logo   = true,
        middle_click_paste      = false,
    },
})

-- See https://wiki.hypr.land/configuring/core/animations/
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}    } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}       } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}    } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}     } })
hl.curve("easeOutCubic",   { type = "bezier", points = { {0.33, 1},    {0.68, 1}    } })
hl.curve("myBezier",       { type = "bezier", points = { {0.05, 0.9},  {0.1, 1.05}  } })

hl.animation({ leaf = "global",        enabled = true, speed = 10,   bezier = "default" })
hl.animation({ leaf = "border",        enabled = true, speed = 5.39, bezier = "easeOutQuint" })
hl.animation({ leaf = "windows",       enabled = true, speed = 4.79, bezier = "myBezier" })
hl.animation({ leaf = "windowsIn",     enabled = true, speed = 4.1,  bezier = "easeOutQuint", style = "popin 87%" })
hl.animation({ leaf = "windowsOut",    enabled = true, speed = 7,    bezier = "myBezier",     style = "popin 80%" })
hl.animation({ leaf = "fadeIn",        enabled = true, speed = 1.73, bezier = "almostLinear" })
hl.animation({ leaf = "fadeOut",       enabled = true, speed = 1.46, bezier = "almostLinear" })
hl.animation({ leaf = "fade",          enabled = true, speed = 3.03, bezier = "quick" })
-- Layers (Waybar, the eww menus and launcher, notifications): short and without overshoot,
-- so menus pop in and resize (dropdowns) snappily instead of gliding/settling
hl.animation({ leaf = "layers",        enabled = true, speed = 1.5,  bezier = "easeOutCubic" })
hl.animation({ leaf = "layersIn",      enabled = true, speed = 1.5,  bezier = "easeOutCubic", style = "fade" })
hl.animation({ leaf = "layersOut",     enabled = true, speed = 1,    bezier = "linear",       style = "fade" })
hl.animation({ leaf = "fadeLayersIn",  enabled = true, speed = 1.2,  bezier = "easeOutCubic" })
hl.animation({ leaf = "fadeLayersOut", enabled = true, speed = 1,    bezier = "linear" })
hl.animation({ leaf = "workspaces",    enabled = true, speed = 6,    bezier = "default" })
hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 6,    bezier = "default" })
hl.animation({ leaf = "workspacesOut", enabled = true, speed = 6,    bezier = "default" })


---------------
---- INPUT ----
---------------

hl.config({
    input = {
        kb_layout  = "es",
        kb_options = "caps:super",

        follow_mouse = 1,
        sensitivity  = 0, -- -1.0 - 1.0, 0 means no modification.

        touchpad = {
            natural_scroll       = true,
            clickfinger_behavior = true,
        },
    },

    gestures = {
        workspace_swipe_touch = true,
    },
})

-- 3-finger horizontal swipe switches workspace
hl.gesture({
    fingers   = 3,
    direction = "horizontal",
    action    = "workspace",
})

-- Per-device config, see https://wiki.hypr.land/configuring/core/devices/
hl.device({
    name        = "epic-mouse-v1",
    sensitivity = -0.5,
})


---------------------
---- KEYBINDINGS ----
---------------------

-- See https://wiki.hypr.land/configuring/core/binds/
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
hl.bind(key("SHIFT + W"), hl.dsp.exec_cmd(wallpaper .. " pick")) -- choose one in the eww picker

-- While an eww menu or the launcher is open, menu.sh switches to this submap: Escape closes
-- it, SUPER+SPACE toggles the launcher. Closing the menu goes back to the normal binds.
hl.define_submap("eww-menu", function()
    hl.bind("Escape",     hl.dsp.exec_cmd(ewwMenu .. " close"))
    hl.bind(key("space"), hl.dsp.exec_cmd(menu))
end)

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


--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------

-- See https://wiki.hypr.land/configuring/core/rules/

-- Ignore maximize requests from all apps
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

-- Fix some dragging issues with XWayland
hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

-- XWayland video bridge (screen sharing helper): keep it invisible
hl.window_rule({
    name  = "xwaylandvideobridge",
    match = { class = "^(xwaylandvideobridge)$" },
    opacity          = "0.0 override",
    no_anim          = true,
    no_initial_focus = true,
    max_size         = "1 1",
    no_blur          = true,
})

-- Unity: allow tiny popup windows, except the main editor and color picker
hl.window_rule({
    name  = "unity-popups",
    match = {
        initial_class = "^(Unity)$",
        initial_title = "negative:^(Unity|Color)$",
    },
    min_size = "1 1",
})

-- hyprpwcenter: open as a centered floating window
hl.window_rule({
    name   = "hyprpwcenter-float",
    match  = { class = "^(hyprpwcenter)$" },
    float  = true,
    size   = "monitor_w*0.45 monitor_h*0.6",
    center = true,
})

-- Blur behind the eww app launcher (its background is translucent, see eww.scss)
hl.layer_rule({
    name  = "eww-launcher-blur",
    match = { namespace = "^(eww-launcher)$" },
    blur  = true,
    ignore_alpha = 0.1,   -- don't blur outside the rounded corners
})

-- Blur behind dunst notifications (their background is translucent, see dunstrc.d/colors.conf)
hl.layer_rule({
    name  = "notifications-blur",
    match = { namespace = "^(notifications)$" },
    blur  = true,
    ignore_alpha = 0.1,   -- don't blur outside the rounded corners
})

-- ONLYOFFICE
hl.window_rule({
    name  = "onlyoffice-tile",
    match = { class = "^(ONLYOFFICE Desktop Editors)$" },
    tile  = true,
})
