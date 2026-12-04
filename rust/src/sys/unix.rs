use std::ffi::CString;
use std::io;
use std::mem::MaybeUninit;
use std::os::unix::io::RawFd;
use std::time::Duration;

use crate::{Error, Result};

#[cfg(target_os = "linux")]
pub const COMPORTS: &[&str] = &[
    "/dev/ttyACM0",
    "/dev/ttyS1",
    "/dev/ttyS2",
    "/dev/ttyS3",
    "/dev/ttyS4",
    "/dev/ttyS5",
    "/dev/ttyS6",
    "/dev/ttyS7",
    "/dev/ttyS8",
    "/dev/ttyS9",
    "/dev/ttyS10",
    "/dev/ttyS11",
    "/dev/ttyS12",
    "/dev/ttyS13",
    "/dev/ttyS14",
    "/dev/ttyS15",
    "/dev/ttyUSB0",
    "/dev/ttyUSB1",
    "/dev/ttyUSB2",
    "/dev/ttyUSB3",
    "/dev/ttyUSB4",
    "/dev/ttyUSB5",
];

#[cfg(not(target_os = "linux"))]
pub const COMPORTS: &[&str] = &[];

#[cfg(target_os = "linux")]
pub const BAUD_RATES: &[u32] = &[
    50, 75, 110, 134, 150, 200, 300, 600, 1200, 1800, 2400, 4800, 9600, 19200, 38400, 57600,
    115200, 230400, 460800, 500000, 576000, 921600, 1000000,
];

#[cfg(not(target_os = "linux"))]
pub const BAUD_RATES: &[u32] = &[
    50, 75, 110, 134, 150, 200, 300, 600, 1200, 1800, 2400, 4800, 9600, 19200, 38400, 57600,
    115200, 230400,
];

fn speed(baud_rate: u32) -> Option<libc::speed_t> {
    use libc::*;
    Some(match baud_rate {
        50 => B50,
        75 => B75,
        110 => B110,
        134 => B134,
        150 => B150,
        200 => B200,
        300 => B300,
        600 => B600,
        1200 => B1200,
        1800 => B1800,
        2400 => B2400,
        4800 => B4800,
        9600 => B9600,
        19200 => B19200,
        38400 => B38400,
        57600 => B57600,
        115200 => B115200,
        230400 => B230400,
        #[cfg(target_os = "linux")]
        460800 => B460800,
        #[cfg(target_os = "linux")]
        500000 => B500000,
        #[cfg(target_os = "linux")]
        576000 => B576000,
        #[cfg(target_os = "linux")]
        921600 => B921600,
        #[cfg(target_os = "linux")]
        1000000 => B1000000,
        _ => return None,
    })
}

fn cvt(ret: libc::c_int) -> io::Result<libc::c_int> {
    if ret == -1 {
        Err(io::Error::last_os_error())
    } else {
        Ok(ret)
    }
}

pub struct Port {
    fd: RawFd,
    old_settings: libc::termios,
    closed: bool,
}

impl Port {
    pub fn open(device: &str, baud_rate: u32) -> Result<Port> {
        let speed = speed(baud_rate).ok_or(Error::InvalidBaudRate(baud_rate))?;
        let path =
            CString::new(device).map_err(|e| io::Error::new(io::ErrorKind::InvalidInput, e))?;

        // O_NONBLOCK so that open() does not wait for the DCD line.
        let fd = cvt(unsafe {
            libc::open(
                path.as_ptr(),
                libc::O_RDWR | libc::O_NOCTTY | libc::O_NONBLOCK | libc::O_CLOEXEC,
            )
        })?;

        match unsafe { configure(fd, speed) } {
            Ok(old_settings) => Ok(Port {
                fd,
                old_settings,
                closed: false,
            }),
            Err(e) => {
                unsafe { libc::close(fd) };
                Err(e.into())
            }
        }
    }

    pub fn read(&mut self, buf: &mut [u8], timeout: Duration) -> io::Result<usize> {
        let mut pfd = libc::pollfd {
            fd: self.fd,
            events: libc::POLLIN,
            revents: 0,
        };
        let ms = timeout.as_millis().min(libc::c_int::MAX as u128) as libc::c_int;
        loop {
            match cvt(unsafe { libc::poll(&mut pfd, 1, ms) }) {
                Ok(0) => return Ok(0),
                Ok(_) => break,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e),
            }
        }
        loop {
            let n = unsafe { libc::read(self.fd, buf.as_mut_ptr().cast(), buf.len()) };
            if n >= 0 {
                return Ok(n as usize);
            }
            let e = io::Error::last_os_error();
            match e.kind() {
                io::ErrorKind::Interrupted => continue,
                io::ErrorKind::WouldBlock => return Ok(0),
                _ => return Err(e),
            }
        }
    }

    pub fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        loop {
            let n = unsafe { libc::write(self.fd, buf.as_ptr().cast(), buf.len()) };
            if n >= 0 {
                return Ok(n as usize);
            }
            let e = io::Error::last_os_error();
            if e.kind() != io::ErrorKind::Interrupted {
                return Err(e);
            }
        }
    }

    pub fn flush(&mut self) -> io::Result<()> {
        cvt(unsafe { libc::tcdrain(self.fd) }).map(drop)
    }

    pub fn is_cts_enabled(&self) -> io::Result<bool> {
        let mut status: libc::c_int = 0;
        cvt(unsafe { libc::ioctl(self.fd, libc::TIOCMGET, &mut status) })?;
        Ok(status & libc::TIOCM_CTS != 0)
    }

    pub fn close(mut self) -> io::Result<()> {
        self.close_inner()
    }

    fn close_inner(&mut self) -> io::Result<()> {
        if self.closed {
            return Ok(());
        }
        self.closed = true;
        // Restore the settings while the descriptor is still open.
        let restored = cvt(unsafe { libc::tcsetattr(self.fd, libc::TCSANOW, &self.old_settings) });
        let closed = cvt(unsafe { libc::close(self.fd) });
        restored.and(closed).map(drop)
    }
}

impl Drop for Port {
    fn drop(&mut self) {
        let _ = self.close_inner();
    }
}

/// Puts `fd` in raw 8N1 mode at `speed` and returns its previous settings.
unsafe fn configure(fd: RawFd, speed: libc::speed_t) -> io::Result<libc::termios> {
    let mut old = MaybeUninit::<libc::termios>::uninit();
    cvt(libc::tcgetattr(fd, old.as_mut_ptr()))?;
    let old = old.assume_init();

    let mut tty: libc::termios = std::mem::zeroed();
    tty.c_cflag = libc::CS8 | libc::CLOCAL | libc::CREAD;
    tty.c_iflag = libc::IGNPAR;
    tty.c_oflag = 0;
    tty.c_lflag = 0;
    tty.c_cc[libc::VMIN] = 0;
    tty.c_cc[libc::VTIME] = 0;
    cvt(libc::cfsetispeed(&mut tty, speed))?;
    cvt(libc::cfsetospeed(&mut tty, speed))?;
    cvt(libc::tcsetattr(fd, libc::TCSANOW, &tty))?;
    cvt(libc::tcflush(fd, libc::TCIOFLUSH))?;

    // Back to blocking writes; reads are bounded by poll() and VMIN/VTIME.
    let flags = cvt(libc::fcntl(fd, libc::F_GETFL))?;
    cvt(libc::fcntl(fd, libc::F_SETFL, flags & !libc::O_NONBLOCK))?;
    Ok(old)
}
