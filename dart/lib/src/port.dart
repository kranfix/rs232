import 'dart:typed_data';

/// What each platform implements.
abstract interface class Port {
  /// Reads up to [maxLength] bytes, waiting at most [timeout] for the
  /// first one. Returns an empty list if nothing arrived.
  Uint8List read(int maxLength, Duration timeout);

  /// Writes [bytes] and returns how many were written.
  int write(Uint8List bytes);

  /// Waits until all written bytes have been transmitted.
  void flush();

  bool get isCtsEnabled;

  /// Restores the previous settings and closes the device.
  void close();
}
