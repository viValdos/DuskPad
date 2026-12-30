# SPDX-License-Identifier: GPL-3.0-or-later
"""Compile and drive the same C packet core used by the app. No external Python modules."""
import ctypes as C
from pathlib import Path
import os, shlex, socket, subprocess, sys, tempfile

ROOT=Path(__file__).resolve().parents[1]
def build():
    if os.environ.get("DUSKPAD_LIB"):
        return Path(os.environ["DUSKPAD_LIB"]).resolve()
    # Apple's bundled Python can be 3.9, predating ignore_cleanup_errors.
    cleanup={"ignore_cleanup_errors":True} if sys.version_info>=(3,10) else {}
    tmp = tempfile.TemporaryDirectory(prefix="DuskPad-Wire-",**cleanup)
    build.keep = tmp
    path = Path(tmp.name) / ("wire.dll" if os.name=="nt" else "wire.dylib" if sys.platform=="darwin" else "wire.so")
    compiler = os.environ.get("DUSKPAD_ZIG")
    cc = [compiler,"cc"] if compiler else shlex.split(os.environ.get("CC","cc"))
    cmd = cc+["-std=c11","-O2","-Wall","-Wextra","-Werror","-pedantic"]
    cmd += ["-dynamiclib"] if sys.platform=="darwin" else ["-shared"] if os.name=="nt" else ["-shared","-fPIC"]
    if os.name=="nt": cmd += ["-lws2_32"]
    subprocess.run(cmd+[str(ROOT/"DSU/DPWire.c"),str(ROOT/"DSU/DPMapper.c"),
                        str(ROOT/"DSU/DPTransport.c"),str(ROOT/"Tests/bridge.c"),"-o",str(path)],check=True)
    return path

u64=C.c_uint64
u32=C.c_uint32
u8=C.c_uint8
ptr=C.c_void_p
sz=C.c_size_t
send_cb=C.CFUNCTYPE(None,ptr,u64,ptr,sz)
class Input(C.Structure):
    _fields_=[("buttons",u32),("sticks",C.c_float*4),("triggers",C.c_float*2),
              ("accel",C.c_float*3),("gyro",C.c_float*3),("x",C.c_uint16),
              ("y",C.c_uint16),("touching",u8),("touchID",u8)]

lib=C.CDLL(str(build()))
def api(name,ret,*args):
    f=getattr(lib,name);f.restype=ret;f.argtypes=list(args)
    return f
server_size=api("server_size",sz)
input_size=api("input_size",sz)
assert input_size()==C.sizeof(Input)
init=api("init_server",None,ptr,u32)
receive=api("receive_packet",C.c_int,ptr,u64,C.c_char_p,sz,u64,send_cb)
tick=api("tick_server",u32,ptr,C.POINTER(Input),u64,send_cb)
active=api("active_slots",u32,ptr,u64)
release=api("release_all",None,ptr,u64,send_cb)
wake=api("wake_server",None,ptr,u64,send_cb)
transport_size=api("transport_size",sz)
start_udp=api("open_socket",C.c_uint16,ptr,u32,u32,C.c_uint16)
pump_udp=api("pump_socket",C.c_int,ptr,C.POINTER(Input),u64)
stop_udp=api("close_socket_test",None,ptr,u64)
socket_active=api("socket_active",u32,ptr,u64)
socket_packets=api("socket_packets",u32,ptr)
socket_failures=api("socket_failures",u32,ptr)
loopback=socket.gethostbyname("localhost")
loopback_int=int.from_bytes(socket.inet_aton(loopback),sys.byteorder)

class LocalTransport:
    def __init__(self):
        self.mem=C.create_string_buffer(transport_size())
    def start(self,port=0,peer=loopback_int):
        self.port=start_udp(self.mem,loopback_int,peer,port)
        if not self.port: raise OSError("Could not bind the test socket")
        return (loopback,self.port)
    def tick(self,state,t):return pump_udp(self.mem,C.byref(state),t)
    def active(self,t):return socket_active(self.mem,t)
    def packets(self):return socket_packets(self.mem)
    def failures(self):return socket_failures(self.mem)
    def close(self,t):stop_udp(self.mem,t)

class Server:
    def __init__(self,ident=0x456789ab):
        self.mem=C.create_string_buffer(server_size())
        self.out=[]
        self.cb=send_cb(lambda _,key,p,n:self.out.append((key,C.string_at(p,n))))
        init(self.mem,ident)
    def receive(self,k,data,t):return receive(self.mem,k,data,len(data),t,self.cb)
    def tick(self,state,t):return tick(self.mem,C.byref(state),t,self.cb)
    def active(self,t):return active(self.mem,t)
    def release(self,t):release(self.mem,t,self.cb)
    def wake(self,k):wake(self.mem,k,self.cb)
    def drain(self):
        items=self.out
        self.out=[]
        return items
