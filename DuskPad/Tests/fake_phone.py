#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Loopback-only phone for real Cemu. Start before opening the DuskPad Test profile.
Usage: python Tests/fake_phone.py --mode sweep
Optional --control path selects a mode by reading a local plain text file.
"""
import argparse,time
from pathlib import Path
from wire import Input,LocalTransport

TICK=10_000
MODES=("neutral","held","sweep","sleep","wake","loss","stop","mic","screen","home","right","up","touch")
# On CPython 3.12 for Windows, monotonic_ns can advance only every 15.6 ms.
# perf_counter_ns uses the high-resolution monotonic performance counter.
def now_us(): return time.perf_counter_ns()//1000

def stimulus(mode,age):
    data=Input()
    data.accel[:]=(0,-1,0)
    if mode=="held":
        data.buttons=(1<<13)|(1<<10)|(1<<9)|(1<<5)|(1<<17)|(1<<18)
        data.sticks[:]=(.8,.6,-.6,-.8)
        data.triggers[1]=.9
        data.touching,data.touchID,data.x,data.y=1,7,960,471
        data.accel[:]=(.25,-.5,-.75)
        data.gyro[:]=(36,-72,90)
    elif mode=="sweep":
        # Cemu calibrates on its first VPAD read, which may be several
        # seconds after DSU registration. Keep all controls neutral at boot.
        if age<5_000_000:return data
        age-=5_000_000
        step=age//350000
        # Interleave neutral states, including after the final stimulus.
        if age%350000 >= 235000: return data
        if step<16:
            data.buttons=1<<step
        elif step<24:
            index=(step-16)//2
            data.sticks[index]=1 if step%2==0 else -1
        elif step<29:
            data.touching=1
            data.touchID=step-20
            data.x,data.y=[(0,0),(1920,0),(0,942),(1920,942),(960,471)][step-24]
        elif step<32:
            data.accel[:]=(.25,-.5,-.75)
            data.gyro[step-29]=[36,-72,90][step-29]
        elif step<35:
            data.buttons=1<<(step-16)
    elif mode in ("mic","screen","home","right","up"):
        data.buttons=1<<{"mic":17,"screen":18,"home":16,"right":5,"up":4}[mode]
    elif mode=="touch":
        data.touching,data.touchID,data.x,data.y=1,42,960,471
    return data

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--control",type=Path)
    parser.add_argument("--mode",choices=MODES,default="neutral")
    parser.add_argument("--seconds",type=int,default=900)
    args=parser.parse_args()
    server=LocalTransport()
    server.start(26760)
    start=now_us()
    deadline=start+args.seconds*1000000
    due=mode_start=last_report=start
    mode="idle"
    next_check=packets=0
    sleeping=False
    print("READY loopback only / DSU 26760",flush=True)
    try:
        while (now:=now_us())<deadline:
            if now>=next_check:
                next_check=now+50000
                new=args.mode
                if args.control:
                    try:new=args.control.read_text(encoding="utf-8-sig").strip()
                    except OSError:new=mode
                if new in MODES and new!=mode:
                    mode=new
                    mode_start=now
                    print(f"{(now-start)/1e6:8.3f} MODE {mode}",flush=True)
                    if mode=="stop":break
                    if mode=="sleep":
                        server.close(now)
                        sleeping=True
                    elif sleeping:
                        server.start(26760)
                        sleeping=False
                        packets=0
            if now>=due:
                if mode not in ("sleep","loss"):
                    if not server.active(now) and mode=="sweep":mode_start=now
                    data=stimulus(mode,max(0,now-mode_start))
                    server.tick(data,now)
                due+=TICK
                if due<=now:due=now+TICK
            if now-last_report>=1000000:
                sent=server.packets()
                pps=round((sent-packets)*1e6/(now-last_report),1)
                print(f"{(now-start)/1e6:8.3f} {mode} active={server.active(now)} "
                      f"pps={pps} errors={server.failures()}",flush=True)
                last_report=now
                packets=sent
            delay=due-now_us()
            if delay>0:time.sleep(min(delay,2500)/1000000)
    finally:
        server.close(now_us())
        print("STOPPED",flush=True)
if __name__=="__main__":main()
