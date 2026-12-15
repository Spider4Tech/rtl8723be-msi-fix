#!/usr/bin/env python3
# poke.py r ADDR [SIZE] | w ADDR VAL [SIZE]  (SIZE 1,2,4) - read/write a register through BAR2 of the RTL8723BE (debug only)
import mmap, struct, sys, os
rw = sys.argv[1]=='w'
fd = os.open('/sys/bus/pci/devices/0000:03:00.0/resource2', os.O_RDWR if rw else os.O_RDONLY)
m = mmap.mmap(fd, 0x4000, prot=mmap.PROT_READ|(mmap.PROT_WRITE if rw else 0))
addr=int(sys.argv[2],16)
if rw:
    val=int(sys.argv[3],16); size=int(sys.argv[4]) if len(sys.argv)>4 else 4
    struct.pack_into({1:'<B',2:'<H',4:'<I'}[size],m,addr,val)
else:
    size=int(sys.argv[3]) if len(sys.argv)>3 else 4
    print('%04x = %0*x'%(addr,size*2,struct.unpack_from({1:'<B',2:'<H',4:'<I'}[size],m,addr)[0]))
