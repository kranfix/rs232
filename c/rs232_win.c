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

#ifndef RS232_WIN_C
#define RS232_WIN_C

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

int kfx_RS232_Init(kfx_RS232 * h, const char * dev_name, int baudrate)
{
  // Device name
  snprintf(h->devname, sizeof(h->devname), "%s", dev_name);
  h->baudr = baudrate;

  h->Cport = kfx_RS232_Open(h->devname, baudrate);
  h->available = (h->Cport != INVALID_HANDLE_VALUE);
  return h->available;
}

int kfx_RS232_ReadByte(kfx_RS232 * h, unsigned char * byte)
{
  DWORD n = 0;
  if(!ReadFile(h->Cport, byte, 1, &n, NULL)) return -1;
  return (int) n;
}

int kfx_RS232_ReadBuf(kfx_RS232 * h, unsigned char *buf, int size)
{
  DWORD n = 0;

  if(size>4096)  size = 4096;

  if(!ReadFile(h->Cport, buf, size, &n, NULL)) return -1;
  return (int) n;
}

int kfx_RS232_WriteByte(kfx_RS232 * h, unsigned char byte)
{
  DWORD n = 0;
  if(!WriteFile(h->Cport, &byte, 1, &n, NULL)) return -1;
  return (int) n;
}

int kfx_RS232_WriteBuf(kfx_RS232 * h, const unsigned char * buf, int size)
{
  DWORD n = 0;
  if(!WriteFile(h->Cport, buf, size, &n, NULL)) return -1;
  return (int) n;
}

void kfx_RS232_Close(kfx_RS232 * h)
{
  CloseHandle(h->Cport);
  h->available = 0;
}

int kfx_RS232_IsCTSEnabled(kfx_RS232 * h)
{
  DWORD status = 0;
  if(!GetCommModemStatus(h->Cport, &status)) return 0;
  return (status & MS_CTS_ON)? 1 : 0;
}

#endif // RS232_WIN_C
