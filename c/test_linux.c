/*
 * Tests of the C library against a pseudo-terminal, so no serial
 * hardware is needed. Run with `make test`.
 */
#define _XOPEN_SOURCE 600
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <termios.h>
#include "rs232.h"

static int failures = 0;

#define CHECK(cond) do { \
    if (!(cond)) { \
      printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
      failures++; \
    } \
  } while (0)

// Creates a pseudo-terminal. Returns the master descriptor and stores
// the path of the slave side, which is opened as if it were a serial port.
static int open_pty(char * path, size_t size) {
  int master = posix_openpt(O_RDWR | O_NOCTTY);
  if (master < 0 || grantpt(master) != 0 || unlockpt(master) != 0) {
    perror("posix_openpt");
    exit(2);
  }
  snprintf(path, size, "%s", ptsname(master));
  return master;
}

// Reads exactly n bytes from fd
static void read_exact(int fd, unsigned char * buf, int n) {
  int got = 0, tries = 0;
  while (got < n && tries++ < 100) {
    int r = read(fd, buf + got, n - got);
    if (r > 0) got += r; else usleep(10000);
  }
  CHECK(got == n);
}

static void test_invalid_baudrate(void) {
  char path[64];
  int master = open_pty(path, sizeof(path));
  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, path, 12345) == 0);
  CHECK(kfx_RS232_IsAvailable(&h) == 0);
  close(master);
}

static void test_missing_device(void) {
  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, "/dev/does-not-exist-rs232", 9600) == 0);
  CHECK(kfx_RS232_IsAvailable(&h) == 0);
}

static void test_write(void) {
  char path[64];
  unsigned char buf[16];
  int master = open_pty(path, sizeof(path));
  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, path, 9600) == 1);
  CHECK(kfx_RS232_IsAvailable(&h) == 1);

  CHECK(kfx_RS232_WriteByte(&h, 'A') == 1);
  read_exact(master, buf, 1);
  CHECK(buf[0] == 'A');

  CHECK(kfx_RS232_WriteBuf(&h, (const unsigned char *) "Hello!", 6) == 6);
  read_exact(master, buf, 6);
  CHECK(memcmp(buf, "Hello!", 6) == 0);

  kfx_RS232_Print(&h, "line\n");
  read_exact(master, buf, 5);
  CHECK(memcmp(buf, "line\n", 5) == 0);

  kfx_RS232_Close(&h);
  CHECK(kfx_RS232_IsAvailable(&h) == 0);
  close(master);
}

static void test_read(void) {
  char path[64];
  unsigned char byte = 0, buf[16];
  int master = open_pty(path, sizeof(path));
  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, path, 9600) == 1);

  // Nothing to read yet: returns at once
  CHECK(kfx_RS232_ReadByte(&h, &byte) <= 0);

  // Raw mode: no CR/LF translation and no line buffering
  CHECK(write(master, "Z", 1) == 1);
  usleep(50000);
  CHECK(kfx_RS232_ReadByte(&h, &byte) == 1);
  CHECK(byte == 'Z');

  CHECK(write(master, "\r\x03x", 3) == 3);
  usleep(50000);
  CHECK(kfx_RS232_ReadBuf(&h, buf, sizeof(buf)) == 3);
  CHECK(memcmp(buf, "\r\x03x", 3) == 0);

  kfx_RS232_Close(&h);
  close(master);
}

static void test_close_restores_settings(void) {
  char path[64];
  struct termios before, during, after;
  int master = open_pty(path, sizeof(path));
  // Our own descriptor on the device, to look at its settings
  int fd = open(path, O_RDWR | O_NOCTTY);
  CHECK(fd >= 0);
  CHECK(tcgetattr(fd, &before) == 0);

  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, path, 19200) == 1);
  CHECK(tcgetattr(fd, &during) == 0);
  CHECK(during.c_lflag == 0);
  CHECK(cfgetospeed(&during) == B19200);

  kfx_RS232_Close(&h);
  CHECK(tcgetattr(fd, &after) == 0);
  CHECK(after.c_iflag == before.c_iflag);
  CHECK(after.c_oflag == before.c_oflag);
  CHECK(after.c_cflag == before.c_cflag);
  CHECK(after.c_lflag == before.c_lflag);

  close(fd);
  close(master);
}

static void test_long_device_name(void) {
  // Longer than the 13 bytes the device name used to have
  const char * name = "/dev/a-rather-long-serial-device-name";
  kfx_RS232 h;
  CHECK(kfx_RS232_Init(&h, name, 9600) == 0);
  CHECK(strcmp(h.devname, name) == 0);
}

int main(void) {
  test_invalid_baudrate();
  test_missing_device();
  test_write();
  test_read();
  test_close_restores_settings();
  test_long_device_name();

  if (failures) {
    printf("%d check(s) failed\n", failures);
    return 1;
  }
  puts("All tests passed");
  return 0;
}
