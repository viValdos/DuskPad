# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate the public profile generator against Cemu VPAD and DSU IDs."""
import importlib.util
from pathlib import Path
import socket
import unittest
import xml.etree.ElementTree as ET

spec=importlib.util.spec_from_file_location("duskpad_profile",Path(__file__).resolve().parents[1]/"Profile.py")
profile=importlib.util.module_from_spec(spec)
spec.loader.exec_module(profile)

class ProfileTests(unittest.TestCase):
    def test_profile(self):
        local=socket.gethostbyname("localhost")
        tree=ET.fromstring(profile.make_profile(local))
        self.assertEqual(tree.findtext("type"),"Wii U GamePad")
        self.assertEqual(tree.findtext("toggle_display"),"0")
        primary,aux=tree.findall("controller")
        for slot,c in enumerate((primary,aux)):
            self.assertEqual(c.findtext("api"),"DSUController")
            self.assertEqual(int(c.findtext("uuid")),slot)
            self.assertEqual(c.findtext("motion"),"true" if not slot else "false")
            self.assertEqual(c.findtext("ip"),local)
            self.assertEqual(int(c.findtext("port")),26760)
        def bindings(c):
            pairs=c.findall("./mappings/entry")
            result={int(p.findtext("mapping")):int(p.findtext("button")) for p in pairs}
            self.assertEqual(len(result),len(pairs))
            return result
        data=bindings(primary)
        self.assertEqual([data[i] for i in range(1,17)],
                         [13,14,12,15,10,11,8,9,3,0,4,6,7,5,1,2])
        self.assertEqual([data[i] for i in range(17,25)],[39,45,44,38,41,47,46,40])
        self.assertEqual(data[27],16)
        self.assertEqual(bindings(aux),{25:14,26:13})
        self.assertEqual(set(data)|set(bindings(aux)),set(range(1,28)))

    def test_invalid_address(self):
        with self.assertRaises(ValueError):
            profile.make_profile("not an IPv4 address")
