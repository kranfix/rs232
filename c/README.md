RS232 for C / C++
=================

A C and C++ library for using the RS232 protocol over Linux and Windows.

## Installation

1) Download the source code:

```
git clone https://github.com/kranfix/rs232.git
cd rs232/c
```

2) Compile for your computer:

With `make` (Linux):

```
make build      # C library:   .build/rs232.o
make buildcc    # C++ library: .build/rs232cc.o
make test       # builds and runs the tests (uses a pseudo-terminal)
make sample     # builds and runs .build/sample
```

By hand, in C (`-x c` because the file ends in `.cc`):

```
gcc -x c -c rs232.cc -o rs232.o
```

In C++:

```
g++ -c rs232.cc -o rs232cc.o
```

For Windows with MinGW:

```
make build buildcc OS=win CC=x86_64-w64-mingw32-gcc CXX=x86_64-w64-mingw32-g++
```

## Files

Header: rs232.h
Main source file: rs232.cc

For Linux:
* In C: rs232_linux.c
* In C++: rs232_linux.cc

For Windows:
* In C: rs232_win.c
* In C++: rs232_win.cc

Sample: sample_linux.c
Tests: test_linux.c

## Available Functions

In C:

```c
int  kfx_RS232_Init(kfx_RS232 *, const char *, int);        // 1 if opened, 0 if not
int  kfx_RS232_IsAvailable(kfx_RS232 *);
int  kfx_RS232_ReadByte(kfx_RS232 *, unsigned char *);      // stores the byte read
int  kfx_RS232_ReadBuf(kfx_RS232 *, unsigned char *, int);
int  kfx_RS232_WriteByte(kfx_RS232 *, unsigned char);
int  kfx_RS232_WriteBuf(kfx_RS232 *, const unsigned char *, int);
void kfx_RS232_Close(kfx_RS232 *);
void kfx_RS232_Print(kfx_RS232 *, const char *);
int  kfx_RS232_IsCTSEnabled(kfx_RS232 *);
```

Reads and writes return the number of bytes transferred, or -1 on error.

In C++ (`kfx::RS232`):

```cpp
RS232(const char *, int);
int    IsAvailable();
char * GetDeviceName();
int    Read(unsigned char &);      // stores the byte read
int    Read(unsigned char *, int);
int    Write(unsigned char);
int    Write(const unsigned char *, int);
void   Print(const char *);
void   Close();
int    IsCTSEnabled();
```

## Samples with an Arduino

See the [Arduino tester](../example/arduino_tester/arduino_tester.ino)
sketch at the top of the repository.
