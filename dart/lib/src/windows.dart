// Windows implementation, through the Win32 communications API.

import 'dart:ffi';
import 'dart:io' show OSError;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'port.dart';
import 'rs232.dart' show Rs232Exception;

const comports = [
  'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', //
  'COM9', 'COM10', 'COM11', 'COM12', 'COM13', 'COM14', 'COM15', 'COM16',
];

const baudRates = [
  110, 300, 600, 1200, 2400, 4800, 9600, 19200, 38400, 57600, 115200, //
  128000, 256000,
];

const _genericRead = 0x80000000;
const _genericWrite = 0x40000000;
const _openExisting = 3;
const _noParity = 0;
const _oneStopBit = 0;
const _maxDword = 0xffffffff;
const _msCtsOn = 0x10;
const _purgeTxclear = 0x4;
const _purgeRxclear = 0x8;

// Bits of DCB's bitfield (see the DCB documentation).
const _fBinary = 1 << 0;
const _fDtrControlEnable = 1 << 4;
const _fRtsControlEnable = 1 << 12;

final class Dcb extends Struct {
  @Uint32()
  external int dcbLength;
  @Uint32()
  external int baudRate;
  @Uint32()
  external int bitfield;
  @Uint16()
  external int wReserved;
  @Uint16()
  external int xonLim;
  @Uint16()
  external int xoffLim;
  @Uint8()
  external int byteSize;
  @Uint8()
  external int parity;
  @Uint8()
  external int stopBits;
  @Int8()
  external int xonChar;
  @Int8()
  external int xoffChar;
  @Int8()
  external int errorChar;
  @Int8()
  external int eofChar;
  @Int8()
  external int evtChar;
  @Uint16()
  external int wReserved1;
}

final class CommTimeouts extends Struct {
  @Uint32()
  external int readIntervalTimeout;
  @Uint32()
  external int readTotalTimeoutMultiplier;
  @Uint32()
  external int readTotalTimeoutConstant;
  @Uint32()
  external int writeTotalTimeoutMultiplier;
  @Uint32()
  external int writeTotalTimeoutConstant;
}

final _kernel32 = DynamicLibrary.open('kernel32.dll');

final _createFile = _kernel32.lookupFunction<
    Pointer<Void> Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>,
        Uint32, Uint32, Pointer<Void>),
    Pointer<Void> Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int,
        Pointer<Void>)>('CreateFileW');
final _closeHandle = _kernel32.lookupFunction<Int32 Function(Pointer<Void>),
    int Function(Pointer<Void>)>('CloseHandle');
final _getCommState = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Dcb>),
    int Function(Pointer<Void>, Pointer<Dcb>)>('GetCommState');
final _setCommState = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Dcb>),
    int Function(Pointer<Void>, Pointer<Dcb>)>('SetCommState');
final _getCommTimeouts = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<CommTimeouts>),
    int Function(Pointer<Void>, Pointer<CommTimeouts>)>('GetCommTimeouts');
final _setCommTimeouts = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<CommTimeouts>),
    int Function(Pointer<Void>, Pointer<CommTimeouts>)>('SetCommTimeouts');
final _purgeComm = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Uint32),
    int Function(Pointer<Void>, int)>('PurgeComm');
final _readFile = _kernel32.lookupFunction<
    Int32 Function(
        Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint32>,
        Pointer<Void>)>('ReadFile');
final _writeFile = _kernel32.lookupFunction<
    Int32 Function(
        Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>),
    int Function(Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint32>,
        Pointer<Void>)>('WriteFile');
final _flushFileBuffers = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>),
    int Function(Pointer<Void>)>('FlushFileBuffers');
final _getCommModemStatus = _kernel32.lookupFunction<
    Int32 Function(Pointer<Void>, Pointer<Uint32>),
    int Function(Pointer<Void>, Pointer<Uint32>)>('GetCommModemStatus');
final _getLastError =
    _kernel32.lookupFunction<Uint32 Function(), int Function()>('GetLastError');

OSError _osError() => OSError('Windows error', _getLastError());

void _check(int ok, String what) {
  if (ok == 0) throw Rs232Exception(what, _osError());
}

class WindowsPort implements Port {
  final Pointer<Void> _handle;
  final Pointer<Dcb> _oldState;
  final Pointer<CommTimeouts> _oldTimeouts;
  Duration? _timeout;
  bool _closed = false;

  WindowsPort._(this._handle, this._oldState, this._oldTimeouts);

  factory WindowsPort.open(String device, int baudRate) {
    // COM10 and above are only reachable through the \\.\ namespace.
    final path = device.startsWith(r'\\.\') ? device : '\\\\.\\$device';
    final wide = path.toNativeUtf16();
    final handle = _createFile(
        wide,
        _genericRead | _genericWrite,
        0, // no sharing
        nullptr, // no security attributes
        _openExisting,
        0, // no overlapped I/O
        nullptr); // no template
    final openError = handle.address == -1 ? _osError() : null;
    malloc.free(wide);
    if (openError != null) {
      throw Rs232Exception('unable to open $device', openError);
    }

    final oldState = calloc<Dcb>();
    final oldTimeouts = calloc<CommTimeouts>();
    final dcb = calloc<Dcb>();
    final timeouts = calloc<CommTimeouts>();
    try {
      oldState.ref.dcbLength = sizeOf<Dcb>();
      _check(_getCommState(handle, oldState), 'unable to read port settings');
      _check(_getCommTimeouts(handle, oldTimeouts), 'unable to read timeouts');

      dcb.ref
        ..dcbLength = sizeOf<Dcb>()
        ..baudRate = baudRate
        ..bitfield = _fBinary | _fDtrControlEnable | _fRtsControlEnable
        ..byteSize = 8
        ..parity = _noParity
        ..stopBits = _oneStopBit;
      _check(_setCommState(handle, dcb), 'unable to adjust port settings');

      timeouts.ref.readIntervalTimeout = _maxDword;
      _check(_setCommTimeouts(handle, timeouts), 'unable to set timeouts');
      _check(_purgeComm(handle, _purgeRxclear | _purgeTxclear),
          'unable to flush the port');
      return WindowsPort._(handle, oldState, oldTimeouts)
        .._timeout = Duration.zero;
    } catch (_) {
      _closeHandle(handle);
      calloc.free(oldState);
      calloc.free(oldTimeouts);
      rethrow;
    } finally {
      calloc.free(dcb);
      calloc.free(timeouts);
    }
  }

  void _setReadTimeout(Duration timeout) {
    if (_timeout == timeout) return;
    final ms = math.min(timeout.inMilliseconds, _maxDword - 1);
    // MAXDWORD/0/0 returns immediately; MAXDWORD/MAXDWORD/n returns as soon
    // as one byte is available or after n milliseconds.
    final t = calloc<CommTimeouts>();
    try {
      t.ref
        ..readIntervalTimeout = _maxDword
        ..readTotalTimeoutMultiplier = ms == 0 ? 0 : _maxDword
        ..readTotalTimeoutConstant = ms;
      _check(_setCommTimeouts(_handle, t), 'unable to set timeouts');
    } finally {
      calloc.free(t);
    }
    _timeout = timeout;
  }

  @override
  Uint8List read(int maxLength, Duration timeout) {
    _setReadTimeout(timeout);
    final buf = malloc<Uint8>(maxLength);
    final n = calloc<Uint32>();
    try {
      _check(_readFile(_handle, buf, maxLength, n, nullptr), 'read failed');
      return Uint8List.fromList(buf.asTypedList(n.value));
    } finally {
      malloc.free(buf);
      calloc.free(n);
    }
  }

  @override
  int write(Uint8List bytes) {
    final buf = malloc<Uint8>(bytes.length);
    final n = calloc<Uint32>();
    try {
      buf.asTypedList(bytes.length).setAll(0, bytes);
      _check(
          _writeFile(_handle, buf, bytes.length, n, nullptr), 'write failed');
      return n.value;
    } finally {
      malloc.free(buf);
      calloc.free(n);
    }
  }

  @override
  void flush() =>
      _check(_flushFileBuffers(_handle), 'unable to flush the port');

  @override
  bool get isCtsEnabled {
    final status = calloc<Uint32>();
    try {
      _check(
          _getCommModemStatus(_handle, status), 'unable to read modem status');
      return status.value & _msCtsOn != 0;
    } finally {
      calloc.free(status);
    }
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    final restoredState = _setCommState(_handle, _oldState);
    final restoredTimeouts = _setCommTimeouts(_handle, _oldTimeouts);
    final restoreError =
        restoredState == 0 || restoredTimeouts == 0 ? _osError() : null;
    calloc.free(_oldState);
    calloc.free(_oldTimeouts);
    _check(_closeHandle(_handle), 'unable to close the port');
    if (restoreError != null) {
      throw Rs232Exception('unable to restore port settings', restoreError);
    }
  }
}
