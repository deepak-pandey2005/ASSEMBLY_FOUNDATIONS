; Kata (34_hardware_port_io_cmos_rtc): Practice kata for 34_hardware_port_io_cmos_rtc: return exit code 42 via sys_exit (60)
section .text
global _start
_start:
        ; TODO: load 42 into edi and invoke sys_exit (eax=60)
    syscall
