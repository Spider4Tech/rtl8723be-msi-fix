#!/usr/bin/env python3
# regdump.py OUTFILE : lit les registres 0x000-0xFFF (32 bits) de la BAR2 du RTL8723BE
import mmap, struct, sys, os
fd = os.open('/sys/bus/pci/devices/0000:03:00.0/resource2', os.O_RDONLY)
m = mmap.mmap(fd, 0x4000, prot=mmap.PROT_READ)
with open(sys.argv[1], 'w') as f:
    for off in range(0, 0x1000, 4):
        v = struct.unpack_from('<I', m, off)[0]
        f.write('%04x %08x\n' % (off, v))
