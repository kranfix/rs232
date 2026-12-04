// A pseudo-terminal, so tests need no serial hardware.

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:rs232/src/linux.dart' show Termios;

final _libc = DynamicLibrary.process();
final _posixOpenpt =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('posix_openpt');
final _grantpt =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('grantpt');
final _unlockpt =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('unlockpt');
final _ptsname = _libc.lookupFunction<Pointer<Utf8> Function(Int),
    Pointer<Utf8> Function(int)>('ptsname');
final _open = _libc.lookupFunction<
    Int Function(Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>),
    int Function(Pointer<Utf8>, int, int)>('open');
final _close =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('close');
final _read = _libc.lookupFunction<IntPtr Function(Int, Pointer<Uint8>, Size),
    int Function(int, Pointer<Uint8>, int)>('read');
final _write = _libc.lookupFunction<IntPtr Function(Int, Pointer<Uint8>, Size),
    int Function(int, Pointer<Uint8>, int)>('write');
final _tcgetattr = _libc.lookupFunction<Int Function(Int, Pointer<Termios>),
    int Function(int, Pointer<Termios>)>('tcgetattr');
final _cfgetospeed = _libc.lookupFunction<Uint32 Function(Pointer<Termios>),
    int Function(Pointer<Termios>)>('cfgetospeed');

const _oRdwr = 0x2;
const _oNoctty = 0x100;
const _oNonblock = 0x800;

/// The controlling side of a pseudo-terminal, plus the path of the other
/// side, which `Rs232` opens as if it were a serial port.
class Pty {
  final int master;
  final String path;

  Pty._(this.master, this.path);

  factory Pty() {
    final master = _posixOpenpt(_oRdwr | _oNoctty | _oNonblock);
    if (master < 0 || _grantpt(master) != 0 || _unlockpt(master) != 0) {
      throw StateError('cannot create a pseudo-terminal');
    }
    return Pty._(master, _ptsname(master).toDartString());
  }

  void write(List<int> data) => writeFd(master, data);

  /// Reads exactly [length] bytes, failing after one second.
  List<int> read(int length) {
    final out = <int>[];
    final buf = malloc<Uint8>(64);
    final deadline = DateTime.now().add(const Duration(seconds: 1));
    try {
      while (out.length < length) {
        if (DateTime.now().isAfter(deadline)) {
          throw StateError('timed out, got $out');
        }
        final n = _read(master, buf, length - out.length);
        if (n > 0) {
          out.addAll(buf.asTypedList(n));
        } else {
          sleep(const Duration(milliseconds: 5));
        }
      }
      return out;
    } finally {
      malloc.free(buf);
    }
  }

  void close() => _close(master);
}

void writeFd(int fd, List<int> data) {
  final buf = malloc<Uint8>(data.length);
  try {
    buf.asTypedList(data.length).setAll(0, data);
    if (_write(fd, buf, data.length) != data.length) {
      throw StateError('short write');
    }
  } finally {
    malloc.free(buf);
  }
}

/// Settings of the terminal at [path], read through a separate descriptor.
class Settings {
  final int iflag, oflag, cflag, lflag, ospeed;
  Settings(this.iflag, this.oflag, this.cflag, this.lflag, this.ospeed);

  static int openFd(String path) {
    final p = path.toNativeUtf8();
    try {
      return _open(p, _oRdwr | _oNoctty, 0);
    } finally {
      malloc.free(p);
    }
  }

  static void closeFd(int fd) => _close(fd);

  factory Settings.of(int fd) {
    final t = calloc<Termios>();
    try {
      if (_tcgetattr(fd, t) != 0) throw StateError('tcgetattr failed');
      final r = t.ref;
      return Settings(r.cIflag, r.cOflag, r.cCflag, r.cLflag, _cfgetospeed(t));
    } finally {
      calloc.free(t);
    }
  }
}

Uint8List bytes(String s) => Uint8List.fromList(s.codeUnits);
