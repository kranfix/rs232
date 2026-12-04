/// A small library for using the RS232 (serial port) protocol.
///
/// This is the Dart port of the C/C++ `kfx_RS232` library found in the
/// `c/` folder of this repository. It talks to the operating system
/// directly through `dart:ffi`: termios on Linux, the Win32
/// communications API on Windows. No native code needs to be built.
library;

export 'src/rs232.dart' show Rs232, Rs232Exception;
