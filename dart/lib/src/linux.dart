// Linux implementation, through termios in the C library.
//
// The constants and the termios layout below are the ones of glibc and
// musl on x86, x86_64, ARM and AArch64 Linux.

import 'dart:ffi';
import 'dart:io' show OSError;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'port.dart';
import 'rs232.dart' show Rs232Exception;

const comports = [
  '/dev/ttyACM0', '/dev/ttyS1', '/dev/ttyS2', '/dev/ttyS3', //
  '/dev/ttyS4', '/dev/ttyS5', '/dev/ttyS6', '/dev/ttyS7',
  '/dev/ttyS8', '/dev/ttyS9', '/dev/ttyS10', '/dev/ttyS11',
  '/dev/ttyS12', '/dev/ttyS13', '/dev/ttyS14', '/dev/ttyS15',
  '/dev/ttyUSB0', '/dev/ttyUSB1', '/dev/ttyUSB2', '/dev/ttyUSB3',
  '/dev/ttyUSB4', '/dev/ttyUSB5',
];

/// Baud rate to its termios `B*` constant.
const _speeds = {
  50: 0x1, 75: 0x2, 110: 0x3, 134: 0x4, 150: 0x5, 200: 0x6, //
  300: 0x7, 600: 0x8, 1200: 0x9, 1800: 0xa, 2400: 0xb, 4800: 0xc,
  9600: 0xd, 19200: 0xe, 38400: 0xf, 57600: 0x1001, 115200: 0x1002,
  230400: 0x1003, 460800: 0x1004, 500000: 0x1005, 576000: 0x1006,
  921600: 0x1007, 1000000: 0x1008,
};

final baudRates = List<int>.unmodifiable(_speeds.keys);

const _oRdwr = 0x2;
const _oNoctty = 0x100;
const _oNonblock = 0x800;
const _oCloexec = 0x80000;
const _fGetfl = 3;
const _fSetfl = 4;
const _cs8 = 0x30;
const _cread = 0x80;
const _clocal = 0x800;
const _ignpar = 0x4;
const _vtime = 5;
const _vmin = 6;
const _tcsanow = 0;
const _tcioflush = 2;
const _tiocmget = 0x5415;
const _tiocmCts = 0x20;
const _pollin = 0x1;
const _eintr = 4;
const _eagain = 11;

final class Termios extends Struct {
  @Uint32()
  external int cIflag;
  @Uint32()
  external int cOflag;
  @Uint32()
  external int cCflag;
  @Uint32()
  external int cLflag;
  @Uint8()
  external int cLine;
  @Array(32)
  external Array<Uint8> cCc;
  @Uint32()
  external int cIspeed;
  @Uint32()
  external int cOspeed;
}

final class PollFd extends Struct {
  @Int()
  external int fd;
  @Short()
  external int events;
  @Short()
  external int revents;
}

final _libc = DynamicLibrary.process();

final _open = _libc.lookupFunction<
    Int Function(Pointer<Utf8>, Int, VarArgs<(UnsignedInt,)>),
    int Function(Pointer<Utf8>, int, int)>('open');
final _close =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('close');
final _read = _libc.lookupFunction<IntPtr Function(Int, Pointer<Uint8>, Size),
    int Function(int, Pointer<Uint8>, int)>('read');
final _write = _libc.lookupFunction<IntPtr Function(Int, Pointer<Uint8>, Size),
    int Function(int, Pointer<Uint8>, int)>('write');
final _poll = _libc.lookupFunction<
    Int Function(Pointer<PollFd>, UnsignedLong, Int),
    int Function(Pointer<PollFd>, int, int)>('poll');
final _fcntl = _libc.lookupFunction<Int Function(Int, Int, VarArgs<(Int,)>),
    int Function(int, int, int)>('fcntl');
final _ioctl = _libc.lookupFunction<
    Int Function(Int, UnsignedLong, VarArgs<(Pointer<Int>,)>),
    int Function(int, int, Pointer<Int>)>('ioctl');
final _tcgetattr = _libc.lookupFunction<Int Function(Int, Pointer<Termios>),
    int Function(int, Pointer<Termios>)>('tcgetattr');
final _tcsetattr = _libc.lookupFunction<
    Int Function(Int, Int, Pointer<Termios>),
    int Function(int, int, Pointer<Termios>)>('tcsetattr');
final _cfsetispeed = _libc.lookupFunction<
    Int Function(Pointer<Termios>, Uint32),
    int Function(Pointer<Termios>, int)>('cfsetispeed');
final _cfsetospeed = _libc.lookupFunction<
    Int Function(Pointer<Termios>, Uint32),
    int Function(Pointer<Termios>, int)>('cfsetospeed');
final _tcflush = _libc
    .lookupFunction<Int Function(Int, Int), int Function(int, int)>('tcflush');
final _tcdrain =
    _libc.lookupFunction<Int Function(Int), int Function(int)>('tcdrain');
final _errnoLocation =
    _libc.lookupFunction<Pointer<Int> Function(), Pointer<Int> Function()>(
        '__errno_location');
final _strerror = _libc.lookupFunction<Pointer<Utf8> Function(Int),
    Pointer<Utf8> Function(int)>('strerror');

int get _errno => _errnoLocation().value;

OSError _osError() {
  final code = _errno;
  return OSError(_strerror(code).toDartString(), code);
}

/// Throws if a libc call returned -1.
int _check(int ret, String what) {
  if (ret == -1) throw Rs232Exception(what, _osError());
  return ret;
}

class LinuxPort implements Port {
  final int _fd;
  final Pointer<Termios> _oldSettings;
  bool _closed = false;

  LinuxPort._(this._fd, this._oldSettings);

  factory LinuxPort.open(String device, int baudRate) {
    final speed = _speeds[baudRate]!;
    final path = device.toNativeUtf8();
    // O_NONBLOCK so that open() does not wait for the DCD line.
    final fd = _open(path, _oRdwr | _oNoctty | _oNonblock | _oCloexec, 0);
    final openError = fd == -1 ? _osError() : null;
    malloc.free(path);
    if (openError != null) {
      throw Rs232Exception('unable to open $device', openError);
    }

    final old = calloc<Termios>();
    final tty = calloc<Termios>();
    try {
      _check(_tcgetattr(fd, old), 'unable to read port settings');
      tty.ref
        ..cCflag = _cs8 | _clocal | _cread
        ..cIflag = _ignpar
        ..cOflag = 0
        ..cLflag = 0;
      tty.ref.cCc[_vmin] = 0;
      tty.ref.cCc[_vtime] = 0;
      _check(_cfsetispeed(tty, speed), 'unable to set the input speed');
      _check(_cfsetospeed(tty, speed), 'unable to set the output speed');
      _check(_tcsetattr(fd, _tcsanow, tty), 'unable to adjust port settings');
      _check(_tcflush(fd, _tcioflush), 'unable to flush the port');
      // Back to blocking writes; reads are bounded by poll() and VMIN/VTIME.
      final flags = _check(_fcntl(fd, _fGetfl, 0), 'unable to read flags');
      _check(_fcntl(fd, _fSetfl, flags & ~_oNonblock), 'unable to set flags');
      return LinuxPort._(fd, old);
    } catch (_) {
      _close(fd);
      calloc.free(old);
      rethrow;
    } finally {
      calloc.free(tty);
    }
  }

  @override
  Uint8List read(int maxLength, Duration timeout) {
    final ms = math.min(timeout.inMilliseconds, 0x7fffffff);
    final pfd = calloc<PollFd>();
    final buf = malloc<Uint8>(maxLength);
    try {
      pfd.ref
        ..fd = _fd
        ..events = _pollin;
      while (true) {
        final ready = _poll(pfd, 1, ms);
        if (ready == 0) return Uint8List(0);
        if (ready > 0) break;
        if (_errno != _eintr) throw Rs232Exception('poll failed', _osError());
      }
      while (true) {
        final n = _read(_fd, buf, maxLength);
        if (n >= 0) return Uint8List.fromList(buf.asTypedList(n));
        final errno = _errno;
        if (errno == _eagain) return Uint8List(0);
        if (errno != _eintr) throw Rs232Exception('read failed', _osError());
      }
    } finally {
      calloc.free(pfd);
      malloc.free(buf);
    }
  }

  @override
  int write(Uint8List bytes) {
    final buf = malloc<Uint8>(bytes.length);
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      while (true) {
        final n = _write(_fd, buf, bytes.length);
        if (n >= 0) return n;
        if (_errno != _eintr) throw Rs232Exception('write failed', _osError());
      }
    } finally {
      malloc.free(buf);
    }
  }

  @override
  void flush() => _check(_tcdrain(_fd), 'unable to drain the port');

  @override
  bool get isCtsEnabled {
    final status = calloc<Int>();
    try {
      _check(_ioctl(_fd, _tiocmget, status), 'unable to read modem status');
      return status.value & _tiocmCts != 0;
    } finally {
      calloc.free(status);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    // Restore the settings while the descriptor is still open.
    final restored = _tcsetattr(_fd, _tcsanow, _oldSettings);
    final restoreError = restored == -1 ? _osError() : null;
    calloc.free(_oldSettings);
    final closed = _close(_fd);
    if (closed == -1) {
      throw Rs232Exception('unable to close the port', _osError());
    }
    if (restoreError != null) {
      throw Rs232Exception('unable to restore port settings', restoreError);
    }
  }
}
