#pragma once
#include <windows.h>
#include <cstdarg>
#include <cstdio>
#include <string>

// Append-only diagnostic log in %LOCALAPPDATA%\CatCursor\catcursor.log.
// Lifecycle events only (start, exit, lock/unlock, resume, failures) — never
// mouse positions. Best effort: logging failures are silently ignored.
inline void ccLog(const wchar_t* fmt, ...){
    wchar_t folder[MAX_PATH]{};
    if(!GetEnvironmentVariableW(L"LOCALAPPDATA",folder,MAX_PATH))return;
    std::wstring dir=std::wstring(folder)+L"\\CatCursor";
    CreateDirectoryW(dir.c_str(),nullptr);
    std::wstring path=dir+L"\\catcursor.log";
    WIN32_FILE_ATTRIBUTE_DATA attr{};
    if(GetFileAttributesExW(path.c_str(),GetFileExInfoStandard,&attr)&&attr.nFileSizeLow>256*1024){
        std::wstring old=path+L".old";
        DeleteFileW(old.c_str());
        MoveFileW(path.c_str(),old.c_str());
    }
    wchar_t msg[900]{};
    va_list ap;va_start(ap,fmt);
    _vsnwprintf_s(msg,_countof(msg),_TRUNCATE,fmt,ap);
    va_end(ap);
    SYSTEMTIME st{};GetLocalTime(&st);
    wchar_t line[1024]{};
    int n=swprintf_s(line,_countof(line),L"%04d-%02d-%02d %02d:%02d:%02d.%03d [%5lu] %ls\r\n",
        int(st.wYear),int(st.wMonth),int(st.wDay),int(st.wHour),int(st.wMinute),int(st.wSecond),int(st.wMilliseconds),GetCurrentProcessId(),msg);
    if(n<=0)return;
    int bytes=WideCharToMultiByte(CP_UTF8,0,line,n,nullptr,0,nullptr,nullptr);
    if(bytes<=0)return;
    std::string utf8((size_t)bytes,'\0');
    WideCharToMultiByte(CP_UTF8,0,line,n,utf8.data(),bytes,nullptr,nullptr);
    HANDLE f=CreateFileW(path.c_str(),FILE_APPEND_DATA,FILE_SHARE_READ|FILE_SHARE_WRITE,nullptr,OPEN_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(f==INVALID_HANDLE_VALUE)return;
    DWORD written=0;
    WriteFile(f,utf8.data(),(DWORD)utf8.size(),&written,nullptr);
    CloseHandle(f);
}