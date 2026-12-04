#include <stdio.h>
#include <unistd.h>
#include "rs232.h"

// Reads what the Arduino tester answers and prints it
static void print_reply(kfx_RS232 * h) {
  unsigned char buf[64];
  int n;

  usleep(500000); // wait for the answer
  while((n = kfx_RS232_ReadBuf(h, buf, sizeof(buf) - 1)) > 0) {
    buf[n] = 0;   // Null character
    fputs((char *) buf, stdout);
  }
}

int main () {
  kfx_RS232 h;  // Port Handler
  char serialPort[] = "/dev/ttyUSB0";
  int baudrate = 9600;
  int isOpen = kfx_RS232_Init(&h, serialPort, baudrate);
  if(!isOpen){
    printf("Serial port %s is not available\n",serialPort);
    return 1;
  }

  // Most Arduinos reset when the port is opened
  sleep(2);

  // Sending a Character
  kfx_RS232_WriteByte(&h, 'A');

  // Reciving a buffer
  print_reply(&h);

  // Sending a buffer
  kfx_RS232_Print(&h, "Hello!");
  print_reply(&h);

  // Closing port
  puts("\nClosing Serialport ...");
  kfx_RS232_Close(&h);

  return 0;
}
