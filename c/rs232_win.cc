/*
***************************************************************************
*
* Author: Frank Andre Moreno Vera
*
* Copyright (C) 2014 Frank Andre Moreno Vera
*
* frankmoreno1993@gmail.com
*
***************************************************************************
*/

#ifndef RS232_WIN_CPP
#define RS232_WIN_CPP

#include "rs232.h"

static const int valid_baudrates[] = {110, 300, 600, 1200, 2400, 4800,
        9600, 19200, 38400, 57600, 115200, 128000, 256000};
static const int n_valid_baudrates =
        sizeof(valid_baudrates) / sizeof(valid_baudrates[0]);

// Opens and configures the port. Returns INVALID_HANDLE_VALUE on failure.
static HANDLE kfx_RS232_Open(const char * devname, int baudrate)
{
  // Looks for a valid baudrate
  int i;
  for (i = 0; i < n_valid_baudrates; i++)
    if (baudrate == valid_baudrates[i])
      break;

  if (i == n_valid_baudrates)
  {
    printf("invalid baudrate\n");
    return INVALID_HANDLE_VALUE;
  }

  char baudr_conf[64];
  sprintf(baudr_conf, "baud=%d data=8 parity=N stop=1", baudrate);

  HANDLE Cport = CreateFileA(devname,
                      GENERIC_READ|GENERIC_WRITE,
                      0,                          /* no share  */
                      NULL,                       /* no security */
                      OPEN_EXISTING,
                      0,                          /* no threads */
                      NULL);                      /* no templates */

  if(Cport == INVALID_HANDLE_VALUE)
  {
    printf("unable to open comport\n");
    return INVALID_HANDLE_VALUE;
  }

  DCB port_settings;
  memset(&port_settings, 0, sizeof(port_settings));  /* clear the new struct  */
  port_settings.DCBlength = sizeof(port_settings);

  if(!BuildCommDCBA(baudr_conf, &port_settings))
  {
    printf("unable to set comport dcb settings\n");
    CloseHandle(Cport);
    return INVALID_HANDLE_VALUE;
  }

  if(!SetCommState(Cport, &port_settings))
  {
    printf("unable to set comport cfg settings\n");
    CloseHandle(Cport);
    return INVALID_HANDLE_VALUE;
  }

  COMMTIMEOUTS Cptimeouts;

  Cptimeouts.ReadIntervalTimeout         = MAXDWORD;
  Cptimeouts.ReadTotalTimeoutMultiplier  = 0;
  Cptimeouts.ReadTotalTimeoutConstant    = 0;
  Cptimeouts.WriteTotalTimeoutMultiplier = 0;
  Cptimeouts.WriteTotalTimeoutConstant   = 0;

  if(!SetCommTimeouts(Cport, &Cptimeouts))
  {
    printf("unable to set comport time-out settings\n");
    CloseHandle(Cport);
    return INVALID_HANDLE_VALUE;
  }

  return Cport;
}

kfx::RS232::RS232(const char * dev_name, int baudrate) : baudr(baudrate)
{
  // Device name
  snprintf(devname, sizeof(devname), "%s", dev_name);

  Cport = kfx_RS232_Open(devname, baudrate);
  available = (Cport != INVALID_HANDLE_VALUE);
}

int kfx::RS232::Read(unsigned char &byte)
{
  DWORD n = 0;
  if(!ReadFile(Cport, &byte, 1, &n, NULL)) return -1;
  return (int) n;
}

int kfx::RS232::Read(unsigned char *buf, int size)
{
  DWORD n = 0;

  if(size>4096)  size = 4096;

  if(!ReadFile(Cport, buf, size, &n, NULL)) return -1;
  return (int) n;
}

int kfx::RS232::Write(unsigned char byte)
{
  DWORD n = 0;
  if(!WriteFile(Cport, &byte, 1, &n, NULL)) return -1;
  return (int) n;
}

int kfx::RS232::Write(const unsigned char * buf, int size)
{
  DWORD n = 0;
  if(!WriteFile(Cport, buf, size, &n, NULL)) return -1;
  return (int) n;
}

void kfx::RS232::Close()
{
  CloseHandle(Cport);
  available = false;
}

int kfx::RS232::IsCTSEnabled()
{
  DWORD status = 0;
  if(!GetCommModemStatus(Cport, &status)) return 0;
  return (status & MS_CTS_ON)? 1 : 0;
}

#endif // RS232_WIN_CPP
