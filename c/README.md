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

With `make` (Linux, C):

```
make build      # builds .build/rs232.o
make sample     # builds and runs .build/sample
```

By hand, in C:

```
gcc -c rs232.cc -o librs232c.a
```

In C++:

```
g++ -c rs232.cc -o librs232cc.a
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

## Available Functions

In C:

```c
int  kfx_RS232_Init(kfx_RS232 *, char *, int);
int  kfx_RS232_IsAvailable(kfx_RS232 *);
int  kfx_RS232_ReadByte(kfx_RS232 *, unsigned char);
int  kfx_RS232_ReadBuf(kfx_RS232 *, unsigned char *, int);
int  kfx_RS232_WriteByte(kfx_RS232 *, unsigned char);
int  kfx_RS232_WriteBuf(kfx_RS232 *, unsigned char *, int);
void kfx_RS232_Close(kfx_RS232 *);
void kfx_RS232_Print(kfx_RS232 *, const char *);
int  kfx_RS232_IsCTSEnabled(kfx_RS232 *);
```

In C++ (`kfx::RS232`):

```cpp
RS232(char *, int);
int    IsAvailable();
char * GetDeviceName();
int    Read(unsigned char);
int    Read(unsigned char *, int);
int    Write(unsigned char);
int    Write(unsigned char *, int);
void   Print(const char *);
void   Close();
int    IsCTSEnabled();
```

## Samples with an Arduino

See the [Arduino tester](../example/arduino_tester/arduino_tester.ino)
sketch at the top of the repository.
