//! A small library for using the RS232 (serial port) protocol.
//!
//! This is the Rust port of the C/C++ `kfx_RS232` library found in the
//! `c/` folder of this repository. It keeps the same shape (open a device
//! at a baud rate, read and write bytes or buffers, print strings, query
//! CTS) with a Rust API: errors are returned as [`Error`], the port is
//! closed and its previous settings restored when the [`Rs232`] value is
//! dropped, and [`std::io::Read`] / [`std::io::Write`] are implemented.
//!
//! The line is configured as 8 data bits, no parity, 1 stop bit (8N1),
//! with no flow control.
//!
//! ```no_run
//! use rs232::Rs232;
//! use std::time::Duration;
//!
//! let mut port = Rs232::open("/dev/ttyUSB0", 9600)?;
//! port.set_timeout(Duration::from_millis(500));
//! port.write_byte(b'A')?;
//!
//! let mut buf = [0u8; 64];
//! let n = port.read_buf(&mut buf)?;
//! println!("{}", String::from_utf8_lossy(&buf[..n]));
//! # Ok::<(), rs232::Error>(())
//! ```

#![warn(missing_docs)]

use std::fmt;
use std::io;
use std::time::Duration;

mod sys;

/// Usual device names for serial ports on the current platform.
///
/// Same list as `Comports` in the C++ version.
pub const COMPORTS: &[&str] = sys::COMPORTS;

/// Baud rates accepted by [`Rs232::open`] on the current platform.
pub const BAUD_RATES: &[u32] = sys::BAUD_RATES;

/// Errors returned by this crate.
#[derive(Debug)]
pub enum Error {
    /// The requested baud rate is not supported on this platform.
    /// See [`BAUD_RATES`].
    InvalidBaudRate(u32),
    /// An error reported by the operating system.
    Io(io::Error),
}

impl fmt::Display for Error {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Error::InvalidBaudRate(b) => write!(f, "invalid baud rate: {b}"),
            Error::Io(e) => write!(f, "{e}"),
        }
    }
}

impl std::error::Error for Error {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        match self {
            Error::Io(e) => Some(e),
            Error::InvalidBaudRate(_) => None,
        }
    }
}

impl From<io::Error> for Error {
    fn from(e: io::Error) -> Self {
        Error::Io(e)
    }
}

impl From<Error> for io::Error {
    fn from(e: Error) -> Self {
        match e {
            Error::Io(e) => e,
            other => io::Error::new(io::ErrorKind::InvalidInput, other.to_string()),
        }
    }
}

/// Result type of this crate.
pub type Result<T> = std::result::Result<T, Error>;

/// An open serial port.
///
/// Reads wait at most [`timeout`](Rs232::timeout) for data (zero by
/// default, so reads return immediately like the C version). Writes block
/// until the bytes are handed to the driver.
pub struct Rs232 {
    port: sys::Port,
    device: String,
    baud_rate: u32,
    timeout: Duration,
}

impl Rs232 {
    /// Opens `device` (for example `/dev/ttyUSB0` or `COM3`) at `baud_rate`,
    /// configured as 8N1 without flow control.
    pub fn open(device: &str, baud_rate: u32) -> Result<Self> {
        let port = sys::Port::open(device, baud_rate)?;
        Ok(Rs232 {
            port,
            device: device.to_owned(),
            baud_rate,
            timeout: Duration::ZERO,
        })
    }

    /// The device name this port was opened with.
    pub fn device_name(&self) -> &str {
        &self.device
    }

    /// The baud rate this port was opened with.
    pub fn baud_rate(&self) -> u32 {
        self.baud_rate
    }

    /// How long reads wait for data before giving up.
    pub fn timeout(&self) -> Duration {
        self.timeout
    }

    /// Sets how long reads wait for data before giving up.
    /// [`Duration::ZERO`] makes reads return immediately.
    pub fn set_timeout(&mut self, timeout: Duration) {
        self.timeout = timeout;
    }

    /// Reads one byte. Returns `None` if no byte arrived within the timeout.
    pub fn read_byte(&mut self) -> Result<Option<u8>> {
        let mut b = [0u8; 1];
        Ok(match self.read_buf(&mut b)? {
            0 => None,
            _ => Some(b[0]),
        })
    }

    /// Reads up to `buf.len()` bytes and returns how many were read.
    /// Returns `0` if nothing arrived within the timeout.
    pub fn read_buf(&mut self, buf: &mut [u8]) -> Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        Ok(self.port.read(buf, self.timeout)?)
    }

    /// Writes one byte.
    pub fn write_byte(&mut self, byte: u8) -> Result<()> {
        self.write_all_bytes(&[byte])
    }

    /// Writes `buf` and returns how many bytes were written, which may be
    /// fewer than `buf.len()`.
    pub fn write_buf(&mut self, buf: &[u8]) -> Result<usize> {
        Ok(self.port.write(buf)?)
    }

    /// Writes the whole string.
    pub fn print(&mut self, text: &str) -> Result<()> {
        self.write_all_bytes(text.as_bytes())
    }

    /// Whether the CTS (clear to send) line is asserted.
    pub fn is_cts_enabled(&self) -> Result<bool> {
        Ok(self.port.is_cts_enabled()?)
    }

    /// Restores the previous port settings and closes the port.
    ///
    /// Dropping the value does the same but ignores errors.
    pub fn close(self) -> Result<()> {
        Ok(self.port.close()?)
    }

    fn write_all_bytes(&mut self, buf: &[u8]) -> Result<()> {
        Ok(io::Write::write_all(self, buf)?)
    }
}

impl fmt::Debug for Rs232 {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.debug_struct("Rs232")
            .field("device", &self.device)
            .field("baud_rate", &self.baud_rate)
            .field("timeout", &self.timeout)
            .finish()
    }
}

/// Fails with [`io::ErrorKind::TimedOut`] when no data arrives within the
/// timeout, since `Ok(0)` means end of stream for [`io::Read`].
impl io::Read for Rs232 {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        match self.port.read(buf, self.timeout)? {
            0 => Err(io::Error::new(io::ErrorKind::TimedOut, "no data received")),
            n => Ok(n),
        }
    }
}

impl io::Write for Rs232 {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.port.write(buf)
    }

    /// Waits until all written bytes have been transmitted.
    fn flush(&mut self) -> io::Result<()> {
        self.port.flush()
    }
}
