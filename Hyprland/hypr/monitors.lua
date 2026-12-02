-- Monitors and workspace placement
-- See https://wiki.hypr.land/configuring/core/monitors/

local M = {}

M.primary = "HDMI-A-1"

hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "auto", scale = 1 })

-- Vertical monitor (rotated 90 degrees)
hl.monitor({ output = "DP-5", mode = "1680x1050@59.88", position = "630x0", scale = 1, transform = 1 })

-- Any other monitor that gets plugged in
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

-- Default workspace on each monitor
-- See https://wiki.hypr.land/configuring/core/rules/workspace-rules/
hl.workspace_rule({ workspace = "1", monitor = "HDMI-A-1", default = true })
hl.workspace_rule({ workspace = "2", monitor = "DP-5",     default = true })

return M
