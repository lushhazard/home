#!/usr/bin/env python3
import gi
gi.require_version("Gtk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from gi.repository import Gtk
from gi.repository import GtkLayerShell as LS

win = Gtk.Window()
win.set_default_size(200, 200)
LS.init_for_window(win)
LS.set_layer(win, LS.Layer.OVERLAY)
LS.set_namespace(win, "ime-overlay")
LS.set_anchor(win, LS.Edge.TOP, True)
LS.set_anchor(win, LS.Edge.LEFT, True)
win.add(Gtk.Label(label="hello world"))
win.connect("destroy", Gtk.main_quit)
win.show_all()
win.set_opacity(0.00)
Gtk.main()
