import 'dart:ffi';

import 'package:rs232/src/linux.dart' show Termios, PollFd;
import 'package:rs232/src/windows.dart' show Dcb, CommTimeouts;
import 'package:test/test.dart';

void main() {
  // Sizes of the C structs, so a wrong field shows up on any platform.
  test('struct layouts match the C headers', () {
    expect(sizeOf<Termios>(), 60); // glibc / musl Linux
    expect(sizeOf<PollFd>(), 8);
    expect(sizeOf<Dcb>(), 28);
    expect(sizeOf<CommTimeouts>(), 20);
  });
}
