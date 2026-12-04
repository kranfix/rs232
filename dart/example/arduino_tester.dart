// Talks to the Arduino tester sketch in `example/arduino_tester`.
//
//     dart run example/arduino_tester.dart /dev/ttyUSB0 9600
import 'dart:io';

import 'package:rs232/rs232.dart';

void main(List<String> args) {
  final device = args.isNotEmpty ? args[0] : '/dev/ttyUSB0';
  final baudRate = args.length > 1 ? int.parse(args[1]) : 9600;

  final Rs232 port;
  try {
    port = Rs232.open(device, baudRate);
  } on Rs232Exception catch (e) {
    stderr.writeln('Serial port $device is not available: $e');
    exitCode = 1;
    return;
  }
  port.timeout = const Duration(milliseconds: 500);

  // Most Arduinos reset when the port is opened.
  sleep(const Duration(seconds: 2));

  // Sending a character
  port.writeByte('A'.codeUnitAt(0));
  stdout.write(readReply(port));

  // Sending a buffer
  port.write('Hello!'.codeUnits);
  stdout.write(readReply(port));

  print('\nClosing serial port ...');
  port.close();
}

/// Reads until the line goes quiet for one timeout.
String readReply(Rs232 port) {
  final reply = <int>[];
  while (true) {
    final chunk = port.read(64);
    if (chunk.isEmpty) break;
    reply.addAll(chunk);
  }
  return String.fromCharCodes(reply);
}
