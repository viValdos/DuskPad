# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the same display, physical-position and Core Motion transforms as iOS."""
import ctypes as C
from itertools import permutations
from math import radians
import unittest
from wire import api,Input

faces=api("face_bits",C.c_uint32,C.c_int)
point=api("point",C.c_int,*([C.c_double]*4),C.POINTER(Input))
vec=C.c_float*3
motion=api("map_reading",C.c_int,C.POINTER(Input),C.c_int,vec,vec,vec,C.c_float,
           C.c_uint8,C.c_uint8,C.c_int)

class MapperTests(unittest.TestCase):
    def test_positions(self):
        for bits in range(16):
            expected=sum(1<<n for i,n in enumerate([13,14,12,15]) if bits&(1<<i))
            self.assertEqual(faces(bits),expected)

    def test_viewports_and_ignored_bars(self):
        for w,h in [(852,393),(932,430),(667,375),(896,414),(1024,768)]:
            W=min(w-96,h*16/9)
            H=W*9/16
            pad=Input()
            for u,v in [(0,0),(0,1),(1,0),(1,1),(.5,.5),(.2,.8)]:
                x,y=(w-W)*.5+u*W,(h-H)*.5+v*H
                self.assertTrue(point(w,h,x,y,C.byref(pad)))
                self.assertEqual((pad.x,pad.y),(round(1920*u),round(942*v)))
            for x,y in [(0,h/2),(w-1,h/2),(w/2,-1),(w/2,h+1),((w-W)/2-.01,h/2)]:
                self.assertFalse(point(w,h,x,y,C.byref(pad)))

    def test_landscape_axes_user_accel_and_gravity(self):
        data=Input()
        for right in [0,1]:
            sign=1 if right else -1
            g=vec(-sign,0,0)
            a=vec(sign*.1,-sign*.25,.5)
            r=vec(sign*radians(30),-sign*radians(60),radians(-90))
            self.assertTrue(motion(C.byref(data),right,g,a,r,1,0,0,0))
            for x,y in zip(data.accel,(.25,-.9,.5)):
                self.assertAlmostEqual(x,y,5)
            for x,y in zip(data.gyro,(60,-30,90)):
                self.assertAlmostEqual(x,y,4)

    def test_all_gyro_swaps_and_inversions(self):
        data=Input()
        for i,axis in enumerate(permutations((1,2,3))):
            for mask in range(8):
                r=vec(radians(-2),radians(-1),radians(-3))
                self.assertTrue(motion(C.byref(data),1,vec(-1,0,0),vec(),r,2,i,mask,0))
                for j,v in enumerate(axis):
                    self.assertAlmostEqual(data.gyro[j],v*(-2 if mask&(1<<j) else 2),4)
                self.assertEqual(tuple(data.accel),(0,-1,0))

    def test_recenter(self):
        d=Input()
        for right in (1,0):
            for g in (vec(0,0,-1),vec(-.8 if right else .8,0,-.6)):
                self.assertTrue(motion(C.byref(d),right,g,vec(),vec(),1,0,0,1))
                for x,y in zip(d.accel,(0,-1,0)):
                    self.assertAlmostEqual(x,y,5)
            self.assertFalse(motion(C.byref(d),right,vec(),vec(),vec(),1,0,0,1))
