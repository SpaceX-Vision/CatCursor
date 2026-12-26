#pragma once
#include <windows.h>
#include <string>

namespace startup {
constexpr wchar_t key[]=L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t name[]=L"CatCursor";
enum class State {off,on,other,error};

inline std::wstring command(){
    wchar_t path[MAX_PATH];
    DWORD len=GetModuleFileName(nullptr,path,MAX_PATH);
    if(!len||len>=MAX_PATH)return {};
    return L"\""+std::wstring(path,len)+L"\" --startup";
}

inline State state(const std::wstring& cmd){
    if(cmd.empty())return State::error;
    wchar_t value[261]{};
    DWORD bytes=sizeof(value);
    auto status=RegGetValue(HKEY_CURRENT_USER,key,name,RRF_RT_REG_SZ,nullptr,value,&bytes);
    if(status==ERROR_FILE_NOT_FOUND||status==ERROR_PATH_NOT_FOUND)return State::off;
    if(status!=ERROR_SUCCESS)return State::error;
    return _wcsicmp(value,cmd.c_str())==0?State::on:State::other;
}

inline void toggle(HWND owner,const std::wstring& cmd){
    if(cmd.empty()||cmd.size()>260){
        MessageBox(owner,L"无法读取程序路径或路径过长，请将程序移到较短的路径后重试。",L"猫猫光标",MB_ICONWARNING);
        return;
    }
    auto current=state(cmd);
    if(current==State::other&&MessageBox(owner,L"已有其他 CatCursor 启动项，是否改用当前程序？",
        L"猫猫光标",MB_YESNO|MB_DEFBUTTON2|MB_ICONQUESTION)!=IDYES)return;
    LSTATUS result=ERROR_ACCESS_DENIED;
    if(current==State::on)
        result=RegDeleteKeyValue(HKEY_CURRENT_USER,key,name);
    else if(current!=State::error)
        result=RegSetKeyValue(HKEY_CURRENT_USER,key,name,REG_SZ,cmd.c_str(),DWORD((cmd.size()+1)*sizeof(wchar_t)));
    if(result!=ERROR_SUCCESS)MessageBox(owner,L"无法更改当前用户的开机自启设置。",L"猫猫光标",MB_ICONERROR);
}
}
