# SPDX-License-Identifier: GPL-3.0-or-later
"""Independent client model based on Cemu 2.6 DSUMessages and DSUControllerProvider."""
from struct import pack, unpack_from
import unittest
from zlib import crc32
from wire import Server, Input

VERSION, INFO, DATA = range(0x100000, 0x100003)
LEASE = 5_000_000
TICK = 10_000

def message(kind, payload=b"", client=0x14335210, version=1001):
    p=pack("<4sHHIII",b"DSUC",version,len(payload)+4,0,client,kind)+payload
    return p[:8]+pack("<I",crc32(p))+p[12:]

def register(slot=0, flags=1, mac=bytes(6), **kw):
    return message(DATA,pack("<BB6s",flags,slot,mac),**kw)

def parse(p):
    magic,rev,size,checksum,ident,kind=unpack_from("<4sHHIII",p)
    if (magic,rev,ident)!=(b"DSUS",1001,0x456789ab) or len(p)!=size+16:
        raise ValueError("header")
    if crc32(p[:8]+bytes(4)+p[12:])!=checksum:
        raise ValueError("checksum")
    if len(p)!={VERSION:24,INFO:32,DATA:100}[kind]:
        raise ValueError("size")
    if kind==VERSION:
        return unpack_from("<H",p,20)[0]
    slot,status,model,transport,mac,battery,active=unpack_from("<4B6s2B",p,20)
    if kind==INFO:
        return slot,status,model,transport,mac,battery,active
    if slot>1 or status!=2 or active!=1:
        raise ValueError("port")
    seq,bits,ps,home,*axes=unpack_from("<IH6B",p,32)
    touch=unpack_from("<BBHH",p,56)
    touch2=unpack_from("<BBHH",p,62)
    stamp,x,y,z,gx,gy,gz=unpack_from("<Q6f",p,68)
    return dict(slot=slot,seq=seq,bits=bits,ps=ps,home=home,axes=axes,
                pressure=p[44:56],touch=touch,touch2=touch2,stamp=stamp,
                accel=(x,-y,-z),gyro=(gx,gy,gz))

class WireTests(unittest.TestCase):
    def setUp(self):
        self.server=Server()
        self.pad=Input()

    def subscribe(self,slot=0,t=0,peer=1,**kw):
        self.assertEqual(self.server.receive(peer,register(slot,**kw),t),1)
        self.assertEqual(self.server.drain(),[],"data requests must not send immediate replies")

    def get(self,t):
        count=self.server.tick(self.pad,t)
        packets=self.server.drain()
        self.assertEqual(count,len(packets))
        return [parse(p) for key,p in packets]

    def test_version_and_ports(self):
        self.assertEqual(self.server.receive(1,message(VERSION),0),1)
        self.assertEqual(parse(self.server.drain()[0][1]),1001)
        request=message(INFO,pack("<I4B",4,0,1,2,3))
        self.assertTrue(self.server.receive(9,request,1))
        info=[parse(p) for k,p in self.server.drain() if k==9]
        self.assertEqual([x[:3] for x in info],[(0,2,2),(1,2,1),(2,0,0),(3,0,0)])
        self.assertNotEqual(info[0][4],info[1][4])
        self.assertEqual(self.get(1),[])

    def test_all_standard_buttons_and_pressure_order(self):
        self.subscribe()
        for bit in range(16):
            self.pad.buttons=1<<bit
            (p,)=self.get(TICK*bit)
            self.assertEqual(p["bits"],1<<bit)
            self.assertEqual(p["pressure"],bytes(255 if i==bit else 0
                             for i in [7,6,5,4,15,14,13,12,11,10,9,8]))
            self.assertEqual((p["ps"],p["home"]),(0,0))

    def test_aux_slot_home_and_release(self):
        self.subscribe(flags=0)
        self.pad.sticks[:]=(1,-1,.6,-.2)
        self.pad.touching=1
        self.pad.gyro[2]=91
        for i,bits in enumerate((0,0x4000,0x2000,0x6000)):
            self.pad.buttons=(i<<17)|(1<<16)|3
            a,b=self.get(i*TICK)
            self.assertEqual((a["bits"],a["ps"],a["home"]),(3,0,1))
            self.assertEqual((b["slot"],b["bits"],b["ps"],b["home"]),(1,bits,0,0))
            self.assertEqual(b["axes"],[128]*4)
            self.assertEqual((b["touch"],b["stamp"],b["gyro"]),((0,)*4,0,(0,)*3))
        self.server.release(3*TICK)
        a,b=[parse(p) for _,p in self.server.drain()]
        self.assertGreater(a["stamp"],3*TICK)
        for p in (a,b):
            self.assertEqual(p["axes"],[128]*4)
            self.assertEqual((p["bits"],p["home"],p["touch"][0]),(0,0,0))
            self.assertEqual(p["pressure"],bytes(12))
        self.assertEqual(self.server.active(4*TICK),0)
        self.assertEqual(self.get(5*TICK),[])

    def test_axes_and_triggers(self):
        self.subscribe()
        self.assertEqual(self.get(0)[0]["axes"],[128]*4)
        self.pad.sticks[:]=(-1,1,2,-2)
        self.pad.triggers[:]=(.25,.75)
        (p,)=self.get(TICK)
        self.assertEqual(p["axes"],[0,255,255,0])
        self.assertEqual(p["pressure"][-2:],bytes([191,64]))
        self.pad.sticks[:]=(float('nan'),float('inf'),0,0)
        self.assertEqual(self.get(2*TICK)[0]["axes"],[128]*4)

    def test_touch_and_motion(self):
        base=(1<<40)+4
        self.subscribe(t=base)
        self.pad.touching=1
        self.pad.accel[:]=(.25,-.5,-.75)
        self.pad.gyro[:]=(36,-72,90)
        for i,(x,y) in enumerate(((0,0),(0,942),(1920,0),(1920,942),(960,471),(65535,65535))):
            self.pad.x,self.pad.y,self.pad.touchID=x,y,250+i
            (p,)=self.get(base+i*TICK)
            self.assertEqual(p["touch"],(1,250+i,min(1920,x),min(942,y)))
            self.assertEqual(p["touch2"],(0,)*4)
            self.assertEqual(p["stamp"],base+i*TICK)
            self.assertEqual(p["seq"],i+1)
            self.assertEqual(p["accel"],(.25,.5,.75))
            self.assertEqual(p["gyro"],(36,-72,90))
        self.pad.touching=0
        self.pad.gyro[1]=float("nan")
        (p,)=self.get(base+6*TICK)
        self.assertEqual(p["touch"],(0,)*4)
        self.assertEqual(p["gyro"][1],0)

    def test_expiry_per_slot_and_peer_and_restart(self):
        self.subscribe(flags=0)
        self.subscribe(t=1_000_000)
        self.subscribe(1,t=2_000_000,peer=5)
        self.assertEqual(self.server.active(LEASE-1),3)
        self.assertEqual([p["slot"] for p in self.get(LEASE)],[0,1])
        self.assertEqual([p["slot"] for p in self.get(LEASE+1_000_000)],[1])
        self.assertEqual(self.get(LEASE+2_000_000),[])
        self.server.wake(1)
        self.assertEqual([parse(p)[0] for _,p in self.server.drain()],[0,1])
        self.assertEqual(self.server.active(8_000_000),0)
        self.subscribe(t=8_000_000,flags=0)
        self.subscribe(1,t=8_000_001,client=123)
        self.assertEqual([p["slot"] for p in self.get(8_010_000)],[1])

    def test_no_feedback_loop_or_burst(self):
        self.subscribe(flags=0)
        # 12 seconds of 1 kHz polling. Re-register after each packet, like Cemu.
        count=0
        for now in range(0,12_000_000,1_000):
            for p in self.get(now):
                count+=1
                self.subscribe(p["slot"],now)
        self.assertEqual(count,2400)
        self.assertEqual(len(self.get(13_000_000)),2)
        self.assertEqual(self.get(13_000_001),[])
        self.assertEqual(self.get(12_999_999),[])

    def test_invalid_requests_and_crc(self):
        good=register()
        bad=[good[:i] for i in range(len(good))]
        bad.extend(good[:i]+bytes([good[i]^1])+good[i+1:] for i in range(len(good)))
        bad += [register(2),register(flags=4),register(version=1000),
                message(INFO,pack("<I4B",5,0,1,2,3)),message(INFO,pack("<IB",1,4)),
                message(0xffffff),message(DATA),message(VERSION,bytes(9))]
        for r in bad:
            self.assertEqual(self.server.receive(1,r,0),0)
        self.assertEqual(self.server.drain(),[])
        self.assertEqual(self.get(0),[])
        self.assertEqual(self.server.receive(1,good+b"extra",1),1)
        self.server.tick(self.pad,TICK)
        (_,frame),=self.server.drain()
        self.assertEqual(len(frame),100)
        with self.assertRaisesRegex(ValueError,"checksum"):
            parse(frame[:99]+bytes([frame[99]^1]))

    def test_mac_and_capacity(self):
        self.server.wake(9)
        mac=parse(self.server.drain()[1][1])[4]
        self.assertFalse(self.server.receive(1,register(0,3,mac),0))
        for peer in range(1,9):
            self.subscribe(peer=peer,flags=2,mac=mac)
        self.assertFalse(self.server.receive(9,register(),1))
        self.assertEqual(self.server.tick(self.pad,TICK),8)
        packets=self.server.drain()
        self.assertEqual({k for k,_ in packets},set(range(1,9)))
        self.assertEqual({(parse(p)["slot"],parse(p)["seq"]) for _,p in packets},{(1,1)})
        self.subscribe(peer=9,t=LEASE)

if __name__=="__main__":
    unittest.main()
