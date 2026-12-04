RS232 for Dart
==============

Dart port of the [C/C++ library](../c/) for using the RS232 protocol
(serial ports) over Linux and Windows.

It is written in pure Dart: it calls the operating system through
`dart:ffi` (termios in the C library on Linux, the Win32 communications
API on Windows), so there is no native code to build or ship.

The port is configured as 8N1 (8 data bits, no parity, 1 stop bit)
without flow control, like the C version.

## Installation

Add it from this repository:

```yaml
dependencies:
  rs232:
    git:
      url: https://github.com/kranfix/rs232
      path: dart
```

## Usage

```dart
import 'package:rs232/rs232.dart';

void main() {
  final port = Rs232.open('/dev/ttyUSB0', 9600); // or 'COM3' on Windows
  port.timeout = const Duration(milliseconds: 500);

  port.writeByte(0x41);
  port.print('Hello!');

  final reply = port.read(64);
  print(String.fromCharCodes(reply));

  port.close();
}
```

## API

Equivalence with the C (`kfx_RS232_*`) and C++ (`kfx::RS232`) versions:

| C                         | C++              | Dart                              |
|---------------------------|------------------|-----------------------------------|
| `kfx_RS232_Init`          | `RS232(...)`     | `Rs232.open(device, baudRate)`    |
| `kfx_RS232_IsAvailable`   | `IsAvailable`    | `open` throws on failure          |
| —                         | `GetDeviceName`  | `deviceName`                      |
| `kfx_RS232_ReadByte`      | `Read(byte)`     | `readByte() -> int?`              |
| `kfx_RS232_ReadBuf`       | `Read(buf, n)`   | `read(maxLength) -> Uint8List`    |
| `kfx_RS232_WriteByte`     | `Write(byte)`    | `writeByte(int)`                  |
| `kfx_RS232_WriteBuf`      | `Write(buf, n)`  | `write(List<int>) -> int`         |
| `kfx_RS232_Print`         | `Print`          | `print(String)`                   |
| `kfx_RS232_Close`         | `Close`          | `close()`                         |
| `kfx_RS232_IsCTSEnabled`  | `IsCTSEnabled`   | `isCtsEnabled`                    |
| `Comports`                | `Comports`       | `Rs232.comports`                  |

Additions:

* `timeout`: how long reads wait for data. The default is zero, so reads
  return immediately like the C version.
* `writeAll(List<int>)` writes every byte; `flush()` waits until they are
  transmitted.
* `Rs232.baudRates` lists the baud rates accepted on the current platform.
* Errors are thrown as `Rs232Exception`, with the `OSError` reported by
  the system.

Calls are synchronous, like `RandomAccessFile`'s `*Sync` methods: a read
with a timeout blocks the isolate. Use a separate isolate if the program
must stay responsive meanwhile.

## Sample with an Arduino

Upload the [Arduino tester](../example/arduino_tester/arduino_tester.ino)
sketch, then run:

```
dart run example/arduino_tester.dart /dev/ttyUSB0 9600
```

## Tests

The tests use a pseudo-terminal instead of a real serial port, so they
run on Linux without hardware:

```
dart test
```
