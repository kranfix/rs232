@TestOn('linux')
library;

import 'dart:io';
import 'dart:isolate';

import 'package:rs232/rs232.dart';
import 'package:test/test.dart';

import 'pty.dart';

void main() {
  late Pty pty;
  setUp(() => pty = Pty());
  tearDown(() => pty.close());

  test('rejects invalid baud rates', () {
    expect(() => Rs232.open(pty.path, 12345), throwsArgumentError);
  });

  test('reports missing devices', () {
    expect(
      () => Rs232.open('/dev/does-not-exist-rs232', 9600),
      throwsA(isA<Rs232Exception>()
          .having((e) => e.osError?.errorCode, 'errno', 2)),
    );
  });

  test('keeps device name and baud rate', () {
    final port = Rs232.open(pty.path, 115200);
    addTearDown(port.close);
    expect(port.deviceName, pty.path);
    expect(port.baudRate, 115200);
    expect(port.timeout, Duration.zero);
    expect(Rs232.comports, contains('/dev/ttyUSB0'));
    expect(Rs232.baudRates, contains(9600));
  });

  test('writes bytes, buffers and strings', () {
    final port = Rs232.open(pty.path, 9600);
    addTearDown(port.close);

    port.writeByte(0x41);
    expect(pty.read(1), bytes('A'));

    expect(port.write(bytes('Hello!')), 6);
    expect(pty.read(6), bytes('Hello!'));

    port.print('ñ\n');
    port.flush();
    expect(pty.read(3), [0xc3, 0xb1, 0x0a]);

    expect(() => port.writeByte(256), throwsRangeError);
  });

  test('reads raw bytes', () {
    final port = Rs232.open(pty.path, 9600);
    addTearDown(port.close);
    port.timeout = const Duration(seconds: 1);

    // Raw mode: no echo, no line buffering, no CR/LF translation.
    pty.write([0x0d, 0x03, 0x78]);
    final got = <int>[];
    while (got.length < 3) {
      final chunk = port.read(8);
      expect(chunk, isNotEmpty);
      got.addAll(chunk);
    }
    expect(got, [0x0d, 0x03, 0x78]);

    pty.write(bytes('Z'));
    expect(port.readByte(), 0x5a);
  });

  test('zero timeout returns immediately', () {
    final port = Rs232.open(pty.path, 9600);
    addTearDown(port.close);
    final watch = Stopwatch()..start();
    expect(port.readByte(), isNull);
    expect(port.read(4), isEmpty);
    expect(watch.elapsed, lessThan(const Duration(milliseconds: 100)));
  });

  test('timeout waits for data', () async {
    final port = Rs232.open(pty.path, 9600);
    addTearDown(port.close);
    port.timeout = const Duration(seconds: 2);

    // The read blocks this isolate, so write from another one.
    final master = pty.master;
    final writer = Isolate.run(() {
      sleep(const Duration(milliseconds: 100));
      writeFd(master, [0x21]);
    });
    expect(port.readByte(), 0x21);
    await writer;

    port.timeout = const Duration(milliseconds: 100);
    final watch = Stopwatch()..start();
    expect(port.readByte(), isNull);
    expect(
        watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 90)));
  });

  test('close restores previous settings', () {
    // Keep our own descriptor on the device to look at its settings.
    final fd = Settings.openFd(pty.path);
    addTearDown(() => Settings.closeFd(fd));

    final before = Settings.of(fd);
    final port = Rs232.open(pty.path, 19200);
    final during = Settings.of(fd);
    expect(during.lflag, 0);
    expect(during.ospeed, 0xe); // B19200

    port.close();
    expect(port.isClosed, isTrue);
    port.close(); // idempotent
    final after = Settings.of(fd);
    expect(after.iflag, before.iflag);
    expect(after.oflag, before.oflag);
    expect(after.cflag, before.cflag);
    expect(after.lflag, before.lflag);

    expect(() => port.readByte(), throwsStateError);
  });
}
