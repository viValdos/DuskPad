#!/usr/bin/env python3
"""Write a named two-slot DSU GamePad profile into a chosen directory.
The address is supplied locally at run time, never embedded in the repository.
"""
import argparse
import ipaddress
import pathlib
import socket
import xml.etree.ElementTree as ET

# VPADController.h -> DSUController.cpp, Controller.h. Both axes positive up.
PRIMARY = {
    1:13, 2:14, 3:12, 4:15,     # A B X Y -> Circle Cross Triangle Square
    5:10, 6:11, 7:8, 8:9,       # L R ZL ZR
    9:3, 10:0,                  # Plus Minus
    11:4, 12:6, 13:7, 14:5,     # D-pad up, down, left, right
    15:1, 16:2,                 # stick click L, R
    17:39, 18:45, 19:44, 20:38, # left stick up, down, left, right
    21:41, 22:47, 23:46, 24:40, # right stick up, down, left, right
    27:16                       # Home -> touchpad click, NOT the PS byte
}
AUX = {25:14, 26:13}            # Mic -> Cross, Screen -> Circle

def make_profile(ip, name="DuskPad"):
    addr = ipaddress.IPv4Address(ip)
    if not addr.is_private or addr.is_multicast or addr.is_unspecified:
        raise ValueError("Use a local Wi-Fi IPv4 address")
    root = ET.Element("emulated_controller")
    def put(parent, key, value):
        ET.SubElement(parent, key).text = str(value)
    put(root,"type","Wii U GamePad")
    put(root,"profile",name)
    put(root,"toggle_display",0)
    for slot, binding in enumerate((PRIMARY, AUX)):
        c = ET.SubElement(root,"controller")
        put(c,"api","DSUController")
        put(c,"uuid",slot)
        put(c,"display_name","Controller " + str(slot+1))
        put(c,"motion","true" if not slot else "false")
        for group in ("axis","rotation","trigger"):
            node = ET.SubElement(c,group)
            put(node,"deadzone","0.08" if group!="trigger" else "0.05")
            put(node,"range","1")
        put(c,"ip",addr)
        put(c,"port",26760)
        table = ET.SubElement(c,"mappings")
        for action, button in binding.items():
            entry = ET.SubElement(table,"entry")
            put(entry,"mapping",action)
            put(entry,"button",button)
    ET.indent(root,space="  ")
    return ET.tostring(root, encoding="utf-8",xml_declaration=True)+b"\n"

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ip", help="iPhone's Wi-Fi IPv4 address or 'loopback' for local testing")
    parser.add_argument("folder", type=pathlib.Path,help="Directory to receive a new profile")
    args = parser.parse_args()
    is_test = args.ip == "loopback"
    ip = socket.gethostbyname("localhost") if is_test else args.ip
    name = "DuskPad Test" if is_test else "DuskPad"
    data = make_profile(ip, name)
    args.folder.mkdir(parents=True,exist_ok=True)
    file = args.folder / (name+".xml")
    with file.open('xb') as f: f.write(data)
    print("Created",file.name, "without modifying any existing profiles.")

if __name__=="__main__": main()
