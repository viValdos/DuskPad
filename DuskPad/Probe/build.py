"""Build the freestanding Cemu diagnostic with Zig 0.15.2 (LLVM)."""
from pathlib import Path
import os, subprocess, sys
here = Path(__file__).resolve().parent
os.chdir(here)
zig = sys.argv[1] if len(sys.argv)>1 else 'zig'
subprocess.run([zig, 'cc', '-target', 'powerpc-freestanding-none', '-mcpu=750', '-Os',
                '-Wall','-Wextra','-Werror','-ffreestanding','-fno-stack-protector',
                '-fno-pic','-fno-builtin','-fno-unwind-tables','-fno-asynchronous-unwind-tables',
                '-c','diagnostic.c','-o','diagnostic.o'],check=True)
subprocess.run([zig,'ld.lld','-m','elf32ppc','-T','diagnostic.ld','--strip-all',
                'diagnostic.o','-o','DuskPad.elf'],check=True)
b = Path('DuskPad.elf').read_bytes()
assert b[:9] == bytes.fromhex("7f454c460102010000")
assert int.from_bytes(b[24:28],'big') == 0x00802000
print("Cemu ELF",len(b),"bytes")
