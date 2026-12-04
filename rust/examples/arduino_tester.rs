//! Talks to the Arduino tester sketch in `example/arduino_tester`.
//!
//! ```text
//! cargo run --example arduino_tester -- /dev/ttyUSB0 9600
//! ```
use std::thread;
use std::time::Duration;

use rs232::Rs232;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut args = std::env::args().skip(1);
    let device = args.next().unwrap_or_else(|| "/dev/ttyUSB0".into());
    let baud_rate = match args.next() {
        Some(b) => b.parse()?,
        None => 9600,
    };

    let mut port = Rs232::open(&device, baud_rate)
        .map_err(|e| format!("serial port {device} is not available: {e}"))?;
    port.set_timeout(Duration::from_millis(500));

    // Most Arduinos reset when the port is opened.
    thread::sleep(Duration::from_secs(2));

    // Sending a character
    port.write_byte(b'A')?;
    print!("{}", read_reply(&mut port)?);

    // Sending a buffer
    port.write_buf(b"Hello!")?;
    print!("{}", read_reply(&mut port)?);

    println!("\nClosing serial port ...");
    port.close()?;
    Ok(())
}

/// Reads until the line goes quiet for one timeout.
fn read_reply(port: &mut Rs232) -> rs232::Result<String> {
    let mut reply = Vec::new();
    let mut buf = [0u8; 64];
    loop {
        match port.read_buf(&mut buf)? {
            0 => break,
            n => reply.extend_from_slice(&buf[..n]),
        }
    }
    Ok(String::from_utf8_lossy(&reply).into_owned())
}
