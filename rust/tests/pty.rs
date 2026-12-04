//! Tests against a pseudo-terminal, so no serial hardware is needed.
#![cfg(target_os = "linux")]

use std::io::{self, Read, Write};
use std::os::unix::io::RawFd;
use std::thread;
use std::time::{Duration, Instant};

use rs232::{Error, Rs232};

/// The controlling side of a pseudo-terminal, plus the path of the
/// other side, which `Rs232` opens as if it were a serial port.
struct Pty {
    master: RawFd,
    path: String,
}

impl Pty {
    fn new() -> Pty {
        unsafe {
            let master = libc::posix_openpt(libc::O_RDWR | libc::O_NOCTTY);
            assert!(master >= 0, "posix_openpt: {}", io::Error::last_os_error());
            assert_eq!(libc::grantpt(master), 0);
            assert_eq!(libc::unlockpt(master), 0);
            let mut name = [0 as libc::c_char; 128];
            assert_eq!(libc::ptsname_r(master, name.as_mut_ptr(), name.len()), 0);
            let path = std::ffi::CStr::from_ptr(name.as_ptr())
                .to_str()
                .unwrap()
                .to_owned();
            Pty { master, path }
        }
    }

    fn write(&self, data: &[u8]) {
        let n = unsafe { libc::write(self.master, data.as_ptr().cast(), data.len()) };
        assert_eq!(n, data.len() as isize);
    }

    /// Reads exactly `len` bytes, failing after one second.
    fn read(&self, len: usize) -> Vec<u8> {
        let mut out = Vec::new();
        let deadline = Instant::now() + Duration::from_secs(1);
        while out.len() < len {
            assert!(Instant::now() < deadline, "timed out, got {out:?}");
            let mut pfd = libc::pollfd {
                fd: self.master,
                events: libc::POLLIN,
                revents: 0,
            };
            if unsafe { libc::poll(&mut pfd, 1, 50) } <= 0 {
                continue;
            }
            let mut buf = [0u8; 64];
            let want = (len - out.len()).min(buf.len());
            let n = unsafe { libc::read(self.master, buf.as_mut_ptr().cast(), want) };
            assert!(n > 0);
            out.extend_from_slice(&buf[..n as usize]);
        }
        out
    }
}

impl Drop for Pty {
    fn drop(&mut self) {
        unsafe { libc::close(self.master) };
    }
}

#[test]
fn rejects_invalid_baud_rate() {
    let pty = Pty::new();
    match Rs232::open(&pty.path, 12345) {
        Err(Error::InvalidBaudRate(12345)) => {}
        other => panic!("unexpected: {other:?}"),
    }
}

#[test]
fn reports_missing_device() {
    match Rs232::open("/dev/does-not-exist-rs232", 9600) {
        Err(Error::Io(e)) => assert_eq!(e.kind(), io::ErrorKind::NotFound),
        other => panic!("unexpected: {other:?}"),
    }
}

#[test]
fn keeps_device_name_and_baud_rate() {
    let pty = Pty::new();
    let port = Rs232::open(&pty.path, 115200).unwrap();
    assert_eq!(port.device_name(), pty.path);
    assert_eq!(port.baud_rate(), 115200);
    assert_eq!(port.timeout(), Duration::ZERO);
}

#[test]
fn writes_bytes_buffers_and_strings() {
    let pty = Pty::new();
    let mut port = Rs232::open(&pty.path, 9600).unwrap();

    port.write_byte(b'A').unwrap();
    assert_eq!(pty.read(1), b"A");

    assert_eq!(port.write_buf(b"Hello!").unwrap(), 6);
    assert_eq!(pty.read(6), b"Hello!");

    port.print("line\n").unwrap();
    assert_eq!(pty.read(5), b"line\n");
}

#[test]
fn reads_raw_bytes() {
    let pty = Pty::new();
    let mut port = Rs232::open(&pty.path, 9600).unwrap();
    port.set_timeout(Duration::from_secs(1));

    // Raw mode: no echo, no line buffering, no CR/LF translation.
    pty.write(b"\r\x03x");
    let mut buf = [0u8; 8];
    let mut got = Vec::new();
    while got.len() < 3 {
        let n = port.read_buf(&mut buf).unwrap();
        assert!(n > 0);
        got.extend_from_slice(&buf[..n]);
    }
    assert_eq!(got, b"\r\x03x");

    pty.write(b"Z");
    assert_eq!(port.read_byte().unwrap(), Some(b'Z'));
}

#[test]
fn zero_timeout_returns_immediately() {
    let pty = Pty::new();
    let mut port = Rs232::open(&pty.path, 9600).unwrap();
    let start = Instant::now();
    assert_eq!(port.read_byte().unwrap(), None);
    assert_eq!(port.read_buf(&mut [0u8; 4]).unwrap(), 0);
    assert!(start.elapsed() < Duration::from_millis(100));
}

#[test]
fn timeout_waits_for_data() {
    let pty = Pty::new();
    let mut port = Rs232::open(&pty.path, 9600).unwrap();
    port.set_timeout(Duration::from_secs(2));

    let master = pty.master;
    let writer = thread::spawn(move || {
        thread::sleep(Duration::from_millis(100));
        let n = unsafe { libc::write(master, b"!".as_ptr().cast(), 1) };
        assert_eq!(n, 1);
    });
    assert_eq!(port.read_byte().unwrap(), Some(b'!'));
    writer.join().unwrap();

    port.set_timeout(Duration::from_millis(100));
    let start = Instant::now();
    assert_eq!(port.read_byte().unwrap(), None);
    assert!(start.elapsed() >= Duration::from_millis(90));
}

#[test]
fn implements_io_traits() {
    let pty = Pty::new();
    let mut port = Rs232::open(&pty.path, 9600).unwrap();

    write!(port, "n={}", 42).unwrap();
    port.flush().unwrap();
    assert_eq!(pty.read(4), b"n=42");

    let err = port.read(&mut [0u8; 4]).unwrap_err();
    assert_eq!(err.kind(), io::ErrorKind::TimedOut);

    port.set_timeout(Duration::from_secs(1));
    pty.write(b"ok");
    let mut buf = [0u8; 2];
    port.read_exact(&mut buf).unwrap();
    assert_eq!(&buf, b"ok");
}

#[test]
fn close_restores_previous_settings() {
    let pty = Pty::new();
    // Keep our own descriptor on the device to look at its settings.
    let path = std::ffi::CString::new(pty.path.clone()).unwrap();
    let fd = unsafe { libc::open(path.as_ptr(), libc::O_RDWR | libc::O_NOCTTY) };
    assert!(fd >= 0);
    let get = || unsafe {
        let mut t: libc::termios = std::mem::zeroed();
        assert_eq!(libc::tcgetattr(fd, &mut t), 0);
        t
    };

    let before = get();
    let port = Rs232::open(&pty.path, 19200).unwrap();
    let during = get();
    assert_eq!(during.c_lflag, 0);
    assert_eq!(unsafe { libc::cfgetospeed(&during) }, libc::B19200);

    port.close().unwrap();
    let after = get();
    assert_eq!(after.c_lflag, before.c_lflag);
    assert_eq!(after.c_iflag, before.c_iflag);
    assert_eq!(after.c_oflag, before.c_oflag);
    assert_eq!(after.c_cflag, before.c_cflag);
    unsafe { libc::close(fd) };
}
