use std::io;
use std::os::windows::ffi::OsStrExt;
use std::ptr;
use std::time::Duration;

use windows_sys::Win32::Devices::Communication::{
    GetCommModemStatus, GetCommState, GetCommTimeouts, PurgeComm, SetCommState, SetCommTimeouts,
    COMMTIMEOUTS, DCB, MS_CTS_ON, NOPARITY, ONESTOPBIT, PURGE_RXCLEAR, PURGE_TXCLEAR,
};
use windows_sys::Win32::Foundation::{
    CloseHandle, GENERIC_READ, GENERIC_WRITE, HANDLE, INVALID_HANDLE_VALUE,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, FlushFileBuffers, ReadFile, WriteFile, OPEN_EXISTING,
};

use crate::{Error, Result};

pub const COMPORTS: &[&str] = &[
    "COM1", "COM2", "COM3", "COM4", "COM5", "COM6", "COM7", "COM8", "COM9", "COM10", "COM11",
    "COM12", "COM13", "COM14", "COM15", "COM16",
];

pub const BAUD_RATES: &[u32] = &[
    110, 300, 600, 1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200, 128000, 256000,
];

// Bits of DCB's bitfield (see the DCB documentation).
const F_BINARY: u32 = 1 << 0;
const F_DTR_CONTROL_ENABLE: u32 = 1 << 4;
const F_RTS_CONTROL_ENABLE: u32 = 1 << 12;

fn cvt(ok: i32) -> io::Result<()> {
    if ok == 0 {
        Err(io::Error::last_os_error())
    } else {
        Ok(())
    }
}

pub struct Port {
    handle: HANDLE,
    old_state: DCB,
    old_timeouts: COMMTIMEOUTS,
    timeout: Option<Duration>,
    closed: bool,
}

impl Port {
    pub fn open(device: &str, baud_rate: u32) -> Result<Port> {
        if !BAUD_RATES.contains(&baud_rate) {
            return Err(Error::InvalidBaudRate(baud_rate));
        }

        // COM10 and above are only reachable through the \\.\ namespace.
        let path = if device.starts_with(r"\\.\") {
            device.to_owned()
        } else {
            format!(r"\\.\{device}")
        };
        let wide: Vec<u16> = std::ffi::OsStr::new(&path)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();

        let handle = unsafe {
            CreateFileW(
                wide.as_ptr(),
                GENERIC_READ | GENERIC_WRITE,
                0,           // no sharing
                ptr::null(), // no security attributes
                OPEN_EXISTING,
                0,               // no overlapped I/O
                ptr::null_mut(), // no template
            )
        };
        if handle == INVALID_HANDLE_VALUE {
            return Err(io::Error::last_os_error().into());
        }

        match unsafe { configure(handle, baud_rate) } {
            Ok((old_state, old_timeouts)) => Ok(Port {
                handle,
                old_state,
                old_timeouts,
                timeout: None,
                closed: false,
            }),
            Err(e) => {
                unsafe { CloseHandle(handle) };
                Err(e.into())
            }
        }
    }

    fn set_read_timeout(&mut self, timeout: Duration) -> io::Result<()> {
        if self.timeout == Some(timeout) {
            return Ok(());
        }
        let ms = timeout.as_millis().min((u32::MAX - 1) as u128) as u32;
        // MAXDWORD/0/0 returns immediately; MAXDWORD/MAXDWORD/n returns as
        // soon as one byte is available or after n milliseconds.
        let timeouts = COMMTIMEOUTS {
            ReadIntervalTimeout: u32::MAX,
            ReadTotalTimeoutMultiplier: if ms == 0 { 0 } else { u32::MAX },
            ReadTotalTimeoutConstant: ms,
            WriteTotalTimeoutMultiplier: 0,
            WriteTotalTimeoutConstant: 0,
        };
        cvt(unsafe { SetCommTimeouts(self.handle, &timeouts) })?;
        self.timeout = Some(timeout);
        Ok(())
    }

    pub fn read(&mut self, buf: &mut [u8], timeout: Duration) -> io::Result<usize> {
        self.set_read_timeout(timeout)?;
        let len = buf.len().min(u32::MAX as usize) as u32;
        let mut n: u32 = 0;
        cvt(unsafe { ReadFile(self.handle, buf.as_mut_ptr(), len, &mut n, ptr::null_mut()) })?;
        Ok(n as usize)
    }

    pub fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        let len = buf.len().min(u32::MAX as usize) as u32;
        let mut n: u32 = 0;
        cvt(unsafe { WriteFile(self.handle, buf.as_ptr(), len, &mut n, ptr::null_mut()) })?;
        Ok(n as usize)
    }

    pub fn flush(&mut self) -> io::Result<()> {
        cvt(unsafe { FlushFileBuffers(self.handle) })
    }

    pub fn is_cts_enabled(&self) -> io::Result<bool> {
        let mut status: u32 = 0;
        cvt(unsafe { GetCommModemStatus(self.handle, &mut status) })?;
        Ok(status & MS_CTS_ON != 0)
    }

    pub fn close(mut self) -> io::Result<()> {
        self.close_inner()
    }

    fn close_inner(&mut self) -> io::Result<()> {
        if self.closed {
            return Ok(());
        }
        self.closed = true;
        let state = cvt(unsafe { SetCommState(self.handle, &self.old_state) });
        let timeouts = cvt(unsafe { SetCommTimeouts(self.handle, &self.old_timeouts) });
        let closed = cvt(unsafe { CloseHandle(self.handle) });
        state.and(timeouts).and(closed)
    }
}

impl Drop for Port {
    fn drop(&mut self) {
        let _ = self.close_inner();
    }
}

/// Puts the port in 8N1 mode at `baud_rate` and returns its previous
/// state and timeouts.
unsafe fn configure(handle: HANDLE, baud_rate: u32) -> io::Result<(DCB, COMMTIMEOUTS)> {
    let mut old_state: DCB = std::mem::zeroed();
    old_state.DCBlength = std::mem::size_of::<DCB>() as u32;
    cvt(GetCommState(handle, &mut old_state))?;

    let mut old_timeouts: COMMTIMEOUTS = std::mem::zeroed();
    cvt(GetCommTimeouts(handle, &mut old_timeouts))?;

    let mut dcb: DCB = std::mem::zeroed();
    dcb.DCBlength = std::mem::size_of::<DCB>() as u32;
    dcb.BaudRate = baud_rate;
    dcb._bitfield = F_BINARY | F_DTR_CONTROL_ENABLE | F_RTS_CONTROL_ENABLE;
    dcb.ByteSize = 8;
    dcb.Parity = NOPARITY;
    dcb.StopBits = ONESTOPBIT;
    cvt(SetCommState(handle, &dcb))?;

    let timeouts = COMMTIMEOUTS {
        ReadIntervalTimeout: u32::MAX,
        ReadTotalTimeoutMultiplier: 0,
        ReadTotalTimeoutConstant: 0,
        WriteTotalTimeoutMultiplier: 0,
        WriteTotalTimeoutConstant: 0,
    };
    cvt(SetCommTimeouts(handle, &timeouts))?;
    cvt(PurgeComm(handle, PURGE_RXCLEAR | PURGE_TXCLEAR))?;
    Ok((old_state, old_timeouts))
}
