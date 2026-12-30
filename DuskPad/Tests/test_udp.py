# SPDX-License-Identifier: GPL-3.0-or-later
"""Actual UDP transport with a local-only client and an injected clock."""
import socket
import unittest
from test_wire import parse,register,message,INFO
from wire import LocalTransport,Input,loopback,loopback_int
from struct import pack

class UdpTests(unittest.TestCase):
    def setUp(self):
        self.sender=LocalTransport()
        self.pad=Input()
        self.client=socket.socket(socket.AF_INET,socket.SOCK_DGRAM)
        self.client.bind((loopback,0))
        self.client.settimeout(.35)
        self.addCleanup(self.client.close)
        self.addCleanup(self.sender.close,100_000_000)

    def recv(self):
        frame,src=self.client.recvfrom(1024)
        self.assertEqual(src,(loopback,self.sender.port))
        return parse(frame)

    def expect_silence(self):
        self.client.settimeout(.025)
        with self.assertRaises(socket.timeout):
            self.client.recvfrom(1024)
        self.client.settimeout(.35)

    def test_subscribe_release_and_wake(self):
        addr=self.sender.start()
        self.pad.buttons=(1<<13)|(1<<17)
        self.client.sendto(message(INFO,pack("<I4B",2,0,1,0,0)),addr)
        self.sender.tick(self.pad,1)
        self.assertEqual([self.recv()[0],self.recv()[0]],[0,1])
        self.client.sendto(register(flags=0),addr)
        self.expect_silence()
        self.sender.tick(self.pad,10_001)
        self.assertEqual([self.recv()["bits"],self.recv()["bits"]],[1<<13,1<<14])
        self.sender.close(12_000)
        frames=[self.recv() for _ in range(6)]
        self.assertEqual([f["bits"] for f in frames],[0]*6)
        self.assertEqual({f["slot"] for f in frames},{0,1})
        addr=self.sender.start(port=addr[1])
        self.sender.tick(self.pad,9_000_000)
        self.assertEqual([self.recv()[0],self.recv()[0]],[0,1])
        self.expect_silence()
        self.client.sendto(register(),addr)
        self.sender.tick(self.pad,9_010_000)
        self.assertEqual(self.recv()["bits"],1<<13)
        self.assertEqual(self.sender.failures(),0)

    def test_different_source_address_rejected(self):
        addr=self.sender.start(peer=loopback_int^1)
        self.client.sendto(register(flags=0),addr)
        self.sender.tick(self.pad,1)
        self.assertEqual(self.sender.active(1),0)
        self.expect_silence()

    def test_real_socket_with_jitter_and_repeated_renewal(self):
        addr=self.sender.start()
        self.client.sendto(register(),addr)
        for i in range(1000):
            t=10_000_000+i*10_000+(i%3)*350
            self.sender.tick(self.pad,t)
            p=self.recv()
            self.assertEqual((p["seq"],p["stamp"]),(i+1,10_000_000+i*10_000))
            self.client.sendto(register(p["slot"]),addr)
            self.assertFalse(self.sender.tick(self.pad,t+30))
        self.assertEqual(self.sender.packets(),1000)
        self.assertEqual(self.sender.failures(),0)
        self.expect_silence()
