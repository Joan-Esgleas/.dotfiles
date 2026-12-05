-- Hyprland config (Lua format, Hyprland >= 0.57)
-- Wiki: https://wiki.hypr.land/configuring/
-- API stubs for your editor's Lua LSP: /usr/share/hypr/stubs/hl.meta.lua


------------------
---- MONITORS ----
------------------

-- The parts you change most often each have their own file next to this one:
--   monitors.lua       monitors and which workspace opens on each
--   keybindings.lua    keybindings and the programs they launch
--   autostart.lua      apps started with Hyprland
--   default-apps.conf  terminal, browser, file manager... (read by scripts/default-app*.sh)

-- Loads one of those files, re-reading it on every reload
local function include(name)
    package.loaded[name] = nil
    return require(name)
end

include("monitors")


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


-------------------
---- AUTOSTART ----
-------------------

include("autostart")


-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------

-- See https://wiki.hypr.land/configuring/core/environment-variables/
-- The display manager starts Hyprland with PATH=/usr/local/bin:/usr/bin, but programs built
-- by hand live in ~/.local/bin: without this, autostart, the bar's menus and the binds can't
-- find them.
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
-- Layers (the bar, its menus and the launcher, notifications): short and without overshoot,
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

include("keybindings")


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

-- Blur behind the app launcher (its background is translucent, see quickshell/menus/Launcher.qml)
hl.layer_rule({
    name  = "launcher-blur",
    match = { namespace = "^(quickshell-launcher)$" },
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
