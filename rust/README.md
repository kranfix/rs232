RS232 for Rust
==============

Rust port of the [C/C++ library](../c/) for using the RS232 protocol
(serial ports) over Linux, macOS and Windows.

The port is configured as 8N1 (8 data bits, no parity, 1 stop bit)
without flow control, like the C version.

## Installation

Add it from this repository:

```toml
[dependencies]
rs232 = { git = "https://github.com/kranfix/rs232" }
```

## Usage

```rust
use rs232::Rs232;
use std::time::Duration;

fn main() -> rs232::Result<()> {
    let mut port = Rs232::open("/dev/ttyUSB0", 9600)?; // or "COM3" on Windows
    port.set_timeout(Duration::from_millis(500));

    port.write_byte(b'A')?;
    port.print("Hello!")?;

    let mut buf = [0u8; 64];
    let n = port.read_buf(&mut buf)?;
    println!("{}", String::from_utf8_lossy(&buf[..n]));

    port.close() // also done when `port` is dropped
}
```

## API

Equivalence with the C (`kfx_RS232_*`) and C++ (`kfx::RS232`) versions:

| C                         | C++              | Rust                                  |
|---------------------------|------------------|---------------------------------------|
| `kfx_RS232_Init`          | `RS232(...)`     | `Rs232::open(device, baud_rate)`      |
| `kfx_RS232_IsAvailable`   | `IsAvailable`    | `open` returns `Result`               |
| —                         | `GetDeviceName`  | `device_name()`                       |
| `kfx_RS232_ReadByte`      | `Read(byte)`     | `read_byte() -> Option<u8>`           |
| `kfx_RS232_ReadBuf`       | `Read(buf, n)`   | `read_buf(&mut [u8]) -> usize`        |
| `kfx_RS232_WriteByte`     | `Write(byte)`    | `write_byte(u8)`                      |
| `kfx_RS232_WriteBuf`      | `Write(buf, n)`  | `write_buf(&[u8]) -> usize`           |
| `kfx_RS232_Print`         | `Print`          | `print(&str)`                         |
| `kfx_RS232_Close`         | `Close`          | `close()` or drop                     |
| `kfx_RS232_IsCTSEnabled`  | `IsCTSEnabled`   | `is_cts_enabled() -> bool`            |
| `Comports`                | `Comports`       | `COMPORTS`                            |

Additions:

* `set_timeout(Duration)`: how long reads wait for data. The default is
  zero, so reads return immediately like the C version.
* `Rs232` implements `std::io::Read` and `std::io::Write`. Since `Ok(0)`
  means end of stream for `Read`, a read that gets no data within the
  timeout fails with `ErrorKind::TimedOut` there.
* `BAUD_RATES` lists the baud rates accepted on the current platform.

## Sample with an Arduino

Upload the [Arduino tester](../example/arduino_tester/arduino_tester.ino)
sketch, then run:

```
cargo run --example arduino_tester -- /dev/ttyUSB0 9600
```

## Tests

The tests use a pseudo-terminal instead of a real serial port, so they
run on Linux without hardware:

```
cargo test
```
