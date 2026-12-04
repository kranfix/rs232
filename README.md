RS232
=====

Libraries for using the RS232 (serial port) protocol over Linux and Windows,
available in several languages.

## Implementations

| Language | Folder     | Status |
|----------|------------|--------|
| C / C++  | [`c/`](c/) | Original implementation |
| Rust     | [`rust/`](rust/) | Port of the C version (Linux, macOS, Windows) |
| Dart     | [`dart/`](dart/) | Port of the C version in pure Dart with FFI (Linux, Windows) |

Each folder is self-contained and has its own README with build
instructions and API documentation.

## Samples with an Arduino

To run the samples, first upload this sketch to your Arduino:

- [Arduino tester](example/arduino_tester/arduino_tester.ino)

The sketch waits for a single byte, echoes it back, then waits for a
buffer and echoes it back too. Every implementation ships a sample that
talks to it.
