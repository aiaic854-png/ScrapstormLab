#!/usr/bin/env python3
"""Packs the scripts in src/ into ScrapstormLab.rbxlx, which Roblox Studio opens."""
from pathlib import Path

here = Path(__file__).resolve().parent
count = 0


def item(cls, name, props="", children=""):
    global count
    count += 1
    return (f'<Item class="{cls}" referent="RBX{count}"><Properties>'
            f'<string name="Name">{name}</string>{props}</Properties>{children}</Item>\n')


def script(cls, name, filename):
    source = (here / "src" / filename).read_text()
    assert "]]>" not in source
    return item(cls, name, f'<ProtectedString name="Source"><![CDATA[{source}]]></ProtectedString>')


xml = '<roblox version="4">\n' + "".join([
    item("Workspace", "Workspace", '<bool name="StreamingEnabled">false</bool>'),
    item("Lighting", "Lighting"),
    item("ReplicatedStorage", "ReplicatedStorage", "",
         script("ModuleScript", "Config", "Config.lua")),
    item("ServerScriptService", "ServerScriptService", "",
         script("Script", "GameServer", "GameServer.server.lua")),
    item("StarterPlayer", "StarterPlayer", "",
         item("StarterPlayerScripts", "StarterPlayerScripts", "",
              script("LocalScript", "GameClient", "GameClient.client.lua"))),
]) + "</roblox>\n"
(here / "ScrapstormLab.rbxlx").write_text(xml)
print("Wrote ScrapstormLab.rbxlx")
