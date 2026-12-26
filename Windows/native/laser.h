#pragma once
#include <cstdio>

inline bool restoreScheme(){return SystemParametersInfo(SPI_SETCURSORS,0,nullptr,0)!=FALSE;}

// Inherit handles rather than re-opening by PID. Even if the parent has
// already crashed when the guard starts, its process object remains valid.
inline int guardMain(const wchar_t* args){
    HANDLE parent=nullptr,active=nullptr;
    if(swscanf_s(args,L"--guard %p %p",&parent,&active)!=2) return 1;
    if(WaitForSingleObject(parent,INFINITE)==WAIT_OBJECT_0 &&
       WaitForSingleObject(active,0)==WAIT_OBJECT_0) restoreScheme();
    return 0;
}
struct Laser {
    HANDLE active=nullptr,guard=nullptr;
    HCURSOR dot=nullptr,blank=nullptr;
    int mode=0;
    HCURSOR make(bool hidden){
        int n=GetSystemMetrics(SM_CXCURSOR);
        BITMAPINFO bi{};
        bi.bmiHeader={sizeof(BITMAPINFOHEADER),n,-n,1,32,BI_RGB};
        void* data=nullptr;
        auto color=CreateDIBSection(nullptr,&bi,DIB_RGB_COLORS,&data,nullptr,0);
        auto mask=CreateBitmap(n,n,1,1,nullptr);
        check(color && mask);
        auto dc=CreateCompatibleDC(nullptr);
        auto old=SelectObject(dc,mask);
        PatBlt(dc,0,0,n,n,hidden?WHITENESS:BLACKNESS);
        SelectObject(dc,old);DeleteDC(dc);
        for(int y=0;y<n;y++)for(int x=0;x<n;x++){
            double r=std::hypot(x-n/2,y-n/2)*32/n;
            int a=hidden?0:r<=5?255:int(std::max(0.,12-r)*17);
            int w=(r<1.1||r>3.5&&r<=5)?a:0;
            static_cast<DWORD*>(data)[y*n+x]=(DWORD(a)<<24)|(a<<16)|(w<<8)|w;
        }
        ICONINFO icon{FALSE,DWORD(n/2),DWORD(n/2),mask,color};
        auto c=CreateIconIndirect(&icon);
        DeleteObject(color);DeleteObject(mask);check(c!=nullptr);
        return c;
    }
    void init(){
        dot=make(false);blank=make(true);
        SECURITY_ATTRIBUTES sa{sizeof(sa),nullptr,TRUE};
        active=CreateEvent(&sa,TRUE,FALSE,nullptr);
        HANDLE parent=OpenProcess(SYNCHRONIZE,TRUE,GetCurrentProcessId());
        check(active&&parent);
        wchar_t exe[MAX_PATH],cmd[2*MAX_PATH];
        GetModuleFileName(nullptr,exe,MAX_PATH);
        swprintf_s(cmd,L"\"%s\" --guard %p %p",exe,parent,active);
        STARTUPINFO si{};si.cb=sizeof(si);
        PROCESS_INFORMATION pi{};
        BOOL ok=CreateProcess(exe,cmd,nullptr,nullptr,TRUE,0,nullptr,nullptr,&si,&pi);
        CloseHandle(parent);check(ok!=FALSE);
        CloseHandle(pi.hThread);guard=pi.hProcess;
    }
    void set(int target){
        if(mode==target)return;
        if(!target){
            if(restoreScheme()){ResetEvent(active);mode=0;}
            return;
        }
        SetEvent(active);mode=target;
        for(int id:{32512,32513,32514,32515,32516,32642,32643,32644,32645,32646,32648,32649,32650,32651}){
            HCURSOR c=CopyCursor(target==2?blank:dot);
            check(c && SetSystemCursor(c,id));
        }
    }
    ~Laser(){
        set(0);
        if(dot)DestroyCursor(dot);
        if(blank)DestroyCursor(blank);
        if(guard)CloseHandle(guard);
        if(active)CloseHandle(active);
    }
};
