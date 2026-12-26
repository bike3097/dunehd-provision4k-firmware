#pragma once
#include "utils/log.h"

// Minimal Kodi ServiceBroker stub for the standalone builtin FastVFS harness:
// FastVFSLog checks IsLoggingUp()/IsLogLevelLogged() before formatting.
class CServiceBroker {
public:
  static bool IsLoggingUp() { return true; }
  static CLog& GetLogging() {
    static CLog logging;
    return logging;
  }
};