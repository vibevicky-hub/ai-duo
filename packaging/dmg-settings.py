# The AI Duo disk image window, for dmgbuild (make-release.sh runs it):
# AI Duo on the left, Applications on the right, the arrow and the words in the background picture
# (tools/make-dmg-background.swift draws it; the icon places here match the ones there).
# dmgbuild writes the window settings itself, without asking Finder to arrange anything.
import os.path

app = defines["app"]                       # build/AI Duo.app
license_file = defines["license"]          # LICENSE, shipped as LICENSE.txt (hidden; the app has a copy too)

format = "UDZO"
files = [app, (license_file, "LICENSE.txt")]
symlinks = {"Applications": "/Applications"}
hide = ["LICENSE.txt"]
icon = defines["icon"]                     # the AI Duo icon for the disk itself

background = defines["background"]         # packaging/dmg-background.png (+ @2x next to it)
window_rect = ((200, 140), (660, 428))      # 400 for the picture plus the title bar
default_view = "icon-view"
show_status_bar = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 14
icon_locations = {
    os.path.basename(app): (170, 200),
    "Applications": (490, 200),
}
