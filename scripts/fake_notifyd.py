#!/usr/bin/env python3
"""A stand-in for the desktop's notification daemon, on a private session bus.

Logs every Notify / CloseNotification call (one JSON line each) and lets a test
"click" a notification:  gdbus call --session --dest org.freedesktop.Notifications \
  --object-path /org/freedesktop/Notifications --method org.test.Control.Click <id> default
"""
import json, sys
from gi.repository import Gio, GLib

LOG = open(sys.argv[1], "a", buffering=1)
XML = """
<node>
  <interface name="org.freedesktop.Notifications">
    <method name="Notify">
      <arg type="s" direction="in"/><arg type="u" direction="in"/><arg type="s" direction="in"/>
      <arg type="s" direction="in"/><arg type="s" direction="in"/><arg type="as" direction="in"/>
      <arg type="a{sv}" direction="in"/><arg type="i" direction="in"/><arg type="u" direction="out"/>
    </method>
    <method name="CloseNotification"><arg type="u" direction="in"/></method>
    <method name="GetCapabilities"><arg type="as" direction="out"/></method>
    <method name="GetServerInformation">
      <arg type="s" direction="out"/><arg type="s" direction="out"/><arg type="s" direction="out"/><arg type="s" direction="out"/>
    </method>
    <signal name="ActionInvoked"><arg type="u"/><arg type="s"/></signal>
    <signal name="ActivationToken"><arg type="u"/><arg type="s"/></signal>
    <signal name="NotificationClosed"><arg type="u"/><arg type="u"/></signal>
  </interface>
  <interface name="org.test.Control">
    <method name="Click"><arg type="u" direction="in"/><arg type="s" direction="in"/></method>
  </interface>
</node>"""
PATH = "/org/freedesktop/Notifications"
state = {"next": 0, "conn": None}


def emit(name, sig, args):
    state["conn"].emit_signal(None, PATH, "org.freedesktop.Notifications", name, GLib.Variant(sig, args))


def call(conn, sender, path, iface, method, params, inv):
    p = params.unpack()
    if method == "Notify":
        state["next"] += 1
        nid = p[1] or state["next"]
        hints = {k: (v if isinstance(v, (str, int, float, bool)) else str(v)) for k, v in p[6].items()}
        LOG.write(json.dumps({"call": "Notify", "id": nid, "app": p[0], "icon": p[2], "summary": p[3],
                              "body": p[4], "actions": p[5], "hints": hints}) + "\n")
        inv.return_value(GLib.Variant("(u)", (nid,)))
    elif method == "CloseNotification":
        LOG.write(json.dumps({"call": "CloseNotification", "id": p[0]}) + "\n")
        emit("NotificationClosed", "(uu)", (p[0], 3))
        inv.return_value(None)
    elif method == "GetCapabilities":
        inv.return_value(GLib.Variant("(as)", (["actions", "body", "body-markup"],)))
    elif method == "GetServerInformation":
        inv.return_value(GLib.Variant("(ssss)", ("fake", "test", "0", "1.2")))
    elif method == "Click":
        LOG.write(json.dumps({"call": "Click", "id": p[0], "key": p[1]}) + "\n")
        emit("ActivationToken", "(us)", (p[0], "fake-token"))
        emit("ActionInvoked", "(us)", (p[0], p[1]))
        inv.return_value(None)


def on_bus(conn, name):
    state["conn"] = conn
    info = Gio.DBusNodeInfo.new_for_xml(XML)
    for iface in info.interfaces:
        conn.register_object(PATH, iface, call, None, None)


def on_name(conn, name):
    LOG.write(json.dumps({"ready": name}) + "\n")


Gio.bus_own_name(Gio.BusType.SESSION, "org.freedesktop.Notifications", Gio.BusNameOwnerFlags.NONE,
                 on_bus, on_name, None)
GLib.MainLoop().run()
