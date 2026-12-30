#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Validate actual VPADRead samples from the portable diagnostic's OSReport log."""
import argparse
from pathlib import Path
import re

BUTTONS = (
    ("Minus", 4), ("L3", 0x40000), ("R3", 0x20000), ("Plus", 8),
    ("Up", 0x200), ("Right", 0x400), ("Down", 0x100), ("Left", 0x800),
    ("ZL", 0x80), ("ZR", 0x40), ("L", 0x20), ("R", 0x10),
    ("X", 0x2000), ("A", 0x8000), ("B", 0x4000), ("Y", 0x1000),
)
AXES = (0x20000000, 0x40000000, 0x10000000, 0x08000000,
        0x02000000, 0x04000000, 0x01000000, 0x00800000)
POINTS = ((0,0), (1280,0), (0,720), (1280,720), (640,360))
GYROS = ((-360,0,0), (0,720,0), (0,0,900))

def read(path):
    lines = path.read_text(encoding="utf-8-sig", errors="replace").splitlines()
    return [tuple(map(int,m[1].split())) for line in lines
            if (m:=re.search(r"\bDUSKPAD ((?:-?\d+ ){13}-?\d+)\s*$",line))]

def close(a, b, tol=1):
    return len(a)==len(b) and all(abs(x-y)<=tol for x,y in zip(a,b))

def check(rows):
    index=0
    def expect(name,pred):
        nonlocal index
        while index<len(rows) and not pred(rows[index]):
            index+=1
        if index==len(rows):
            raise ValueError(f"No matching VPAD sample for {name} in sequence")
        index+=1
        return rows[index-1]
    neutral=lambda v: v[:6]==(0,)*6 and close(v[11:], (0,0,0), 3)
    for name,b in BUTTONS:
        expect(name,lambda v:v[0]==b and v[1:6]==(0,)*5)
        expect(name+" release",neutral)
    print("PASS  All 16 standard button presses and releases in order")
    for i,mask in enumerate(AXES):
        axes=[0]*4
        axes[i//2]=1000 if i%2==0 else -1000
        expect(f"axis {i}",lambda v:v[0]==mask and close(v[1:5],axes,2))
        expect(f"axis {i} return",neutral)
    print("PASS  All 8 stick directions, full range and return to center")
    points=[]
    for p in POINTS:
        row=expect(f"touch {p}",lambda v:v[5] and close(v[6:8],p))
        points.append(str(row[6:8]))
        expect("touch release",neutral)
    print("PASS  Calibrated VPAD touch within 1 pixel at",", ".join(points))
    for gyro in GYROS:
        expect("motion",lambda v:close(v[8:11],(-250,-500,750),2) and close(v[11:],gyro,5))
        expect("motion release",neutral)
    print("PASS  Acceleration and all 3 rotation rates match Cemu's VPAD conversion")
    print("Home, Mic and Screen are separate Cemu functions outside the standard VPAD hold mask.")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("log",type=Path)
    check(read(p.parse_args().log))
