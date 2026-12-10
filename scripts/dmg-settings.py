# dmgbuild settings for AEOT's installer window (used by scripts/make-dmg.sh).
# Layout must match scripts/make-dmg-background.swift: 600×380 pt window, the app at (150, 170),
# Applications at (450, 170), 112 pt icons.
import os

app = defines["app"]
app_name = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines.get("volume_icon")

background = defines["background"]
window_rect = ((200, 120), (600, 380))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
include_icon_view_settings = True
show_icon_preview = False
arrange_by = None
icon_size = 112
text_size = 13
label_pos = "bottom"
icon_locations = {
    app_name: (150, 170),
    "Applications": (450, 170),
}
