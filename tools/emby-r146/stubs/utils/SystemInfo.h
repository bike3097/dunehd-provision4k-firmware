/*
 *  Test-only stub of Kodi's xbmc/utils/SystemInfo.h.
 *
 *  Scope: EmbyClient.cpp only uses CSysInfo::GetVersionShort() to build the
 *  X-Emby-Authorization header.
 */

#pragma once

#include <string>

class CSysInfo
{
public:
  static std::string GetVersionShort() { return "21.0-embytest"; }
};
