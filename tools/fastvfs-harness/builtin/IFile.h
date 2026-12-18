#pragma once
#include <cstddef>
#include <cstdint>
#include <sys/types.h>
#include <sys/stat.h>
#include <ctime>
#include "URL.h"
#undef st_atime
#undef st_mtime
#undef st_ctime
struct __stat64 { int64_t st_size = 0; uint32_t st_mode = 0; time_t st_mtime = 0; time_t st_atime = 0; };
#ifndef _S_IFDIR
#define _S_IFDIR 0040000
#define _S_IFREG 0100000
#endif
namespace XFILE {
enum EIoControl { IOCTRL_SEEK_POSSIBLE = 0 };
class IFile {
public:
  virtual ~IFile() = default;
  virtual bool Open(const CURL&) = 0;
  virtual bool OpenForWrite(const CURL&, bool) = 0;
  virtual bool ReOpen(const CURL&) = 0;
  virtual bool Exists(const CURL&) = 0;
  virtual int Stat(const CURL&, struct __stat64*) = 0;
  virtual ssize_t Read(void*, size_t) = 0;
  virtual ssize_t Write(const void*, size_t) = 0;
  virtual int64_t Seek(int64_t, int) = 0;
  virtual void Close() = 0;
  virtual int Truncate(int64_t) = 0;
  virtual int64_t GetPosition() = 0;
  virtual int64_t GetLength() = 0;
  virtual int GetChunkSize() = 0;
  virtual int IoControl(EIoControl, void*) = 0;
  virtual bool Delete(const CURL&) = 0;
  virtual bool Rename(const CURL&, const CURL&) = 0;
};
}
