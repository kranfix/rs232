import 'dart:convert';
import 'dart:io' show OSError, Platform;
import 'dart:typed_data';

import 'linux.dart' as linux;
import 'port.dart';
import 'windows.dart' as windows;

/// An error reported while opening or using a serial port.
class Rs232Exception implements Exception {
  /// What was being done.
  final String message;

  /// The error reported by the operating system, if any.
  final OSError? osError;

  const Rs232Exception(this.message, [this.osError]);

  @override
  String toString() => osError == null
      ? 'Rs232Exception: $message'
      : 'Rs232Exception: $message ($osError)';
}

/// An open serial port, configured as 8N1 (8 data bits, no parity,
/// 1 stop bit) without flow control.
///
/// ```dart
/// final port = Rs232.open('/dev/ttyUSB0', 9600);
/// port.timeout = const Duration(milliseconds: 500);
/// port.writeByte(0x41);
/// print(String.fromCharCodes(port.read(64)));
/// port.close();
/// ```
///
/// Reads wait at most [timeout] for data (zero by default, so they return
/// immediately like the C version). Writes block until the bytes are
/// handed to the driver. All calls are synchronous: run the port in its
/// own isolate if the program must stay responsive meanwhile.
class Rs232 {
  /// Usual device names for serial ports on the current platform.
  ///
  /// Same list as `Comports` in the C++ version.
  static List<String> get comports =>
      Platform.isWindows ? windows.comports : linux.comports;

  /// Baud rates accepted by [Rs232.open] on the current platform.
  static List<int> get baudRates =>
      Platform.isWindows ? windows.baudRates : linux.baudRates;

  /// The device name this port was opened with.
  final String deviceName;

  /// The baud rate this port was opened with.
  final int baudRate;

  /// How long reads wait for data before giving up.
  /// [Duration.zero] makes reads return immediately.
  Duration timeout = Duration.zero;

  final Port _port;
  bool _closed = false;

  Rs232._(this.deviceName, this.baudRate, this._port);

  /// Opens [device] (for example `/dev/ttyUSB0` or `COM3`) at [baudRate].
  ///
  /// Throws an [ArgumentError] if [baudRate] is not in [baudRates], an
  /// [UnsupportedError] on platforms other than Linux and Windows, and an
  /// [Rs232Exception] if the device cannot be opened or configured.
  factory Rs232.open(String device, int baudRate) {
    if (!baudRates.contains(baudRate)) {
      throw ArgumentError.value(baudRate, 'baudRate', 'invalid baud rate');
    }
    final Port port;
    if (Platform.isLinux) {
      port = linux.LinuxPort.open(device, baudRate);
    } else if (Platform.isWindows) {
      port = windows.WindowsPort.open(device, baudRate);
    } else {
      throw UnsupportedError(
          'rs232 supports Linux and Windows, not ${Platform.operatingSystem}');
    }
    return Rs232._(device, baudRate, port);
  }

  /// Whether [close] has been called.
  bool get isClosed => _closed;

  /// Reads one byte. Returns `null` if no byte arrived within [timeout].
  int? readByte() {
    final bytes = read(1);
    return bytes.isEmpty ? null : bytes[0];
  }

  /// Reads up to [maxLength] bytes. Returns an empty list if nothing
  /// arrived within [timeout].
  Uint8List read(int maxLength) {
    _checkOpen();
    RangeError.checkNotNegative(maxLength, 'maxLength');
    if (maxLength == 0) return Uint8List(0);
    return _port.read(maxLength, timeout);
  }

  /// Writes one byte (0 to 255).
  void writeByte(int byte) {
    RangeError.checkValueInInterval(byte, 0, 255, 'byte');
    writeAll([byte]);
  }

  /// Writes [bytes] and returns how many were written, which may be fewer
  /// than `bytes.length`.
  int write(List<int> bytes) {
    _checkOpen();
    if (bytes.isEmpty) return 0;
    return _port.write(_toBytes(bytes));
  }

  /// Writes all of [bytes].
  void writeAll(List<int> bytes) {
    _checkOpen();
    var data = _toBytes(bytes);
    while (data.isNotEmpty) {
      final n = _port.write(data);
      data = Uint8List.sublistView(data, n);
    }
  }

  /// Writes [text], encoded with [encoding] (UTF-8 by default).
  void print(String text, {Encoding encoding = utf8}) =>
      writeAll(encoding.encode(text));

  /// Waits until all written bytes have been transmitted.
  void flush() {
    _checkOpen();
    _port.flush();
  }

  /// Whether the CTS (clear to send) line is asserted.
  bool get isCtsEnabled {
    _checkOpen();
    return _port.isCtsEnabled;
  }

  /// Restores the previous port settings and closes the port.
  /// Calling it again does nothing.
  void close() {
    if (_closed) return;
    _closed = true;
    _port.close();
  }

  void _checkOpen() {
    if (_closed) throw StateError('$deviceName is closed');
  }

  static Uint8List _toBytes(List<int> bytes) =>
      bytes is Uint8List ? bytes : Uint8List.fromList(bytes);

  @override
  String toString() => 'Rs232($deviceName, $baudRate)';
}
