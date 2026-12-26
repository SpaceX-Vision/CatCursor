#pragma once
#include <cstdio>
#include <cstring>
#include <vector>
#include <algorithm>
#include "cursors.h"

inline bool restoreScheme(){return SystemParametersInfo(SPI_SETCURSORS,0,nullptr,0)!=FALSE;}

// Inherit handles rather than re-opening by PID, so PID reuse can never make
// the guard reset cursors while a newer CatCursor is still running.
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
    HCURSOR shapes[cursors::SHAPE_COUNT]{};
    bool adaptive=true;
    int mode=0;
    // All cursor bitmaps are built from the same rasterizer as the preview sheet.
    static HCURSOR fromPixels(const uint32_t* pixels,int n,bool hidden){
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
        memcpy(data,pixels,size_t(n)*n*4);
        ICONINFO icon{FALSE,DWORD(n/2),DWORD(n/2),mask,color};
        auto c=CreateIconIndirect(&icon);
        DeleteObject(color);DeleteObject(mask);check(c!=nullptr);
        return c;
    }
    HCURSOR make(bool hidden){
        int n=GetSystemMetrics(SM_CXCURSOR);
        std::vector<uint32_t> pixels(size_t(n)*n,0);
        if(!hidden) cursors::rasterize(cursors::DOT,n,pixels.data());
        return fromPixels(pixels.data(),n,hidden);
    }
    HCURSOR makeShape(cursors::Shape shape){
        int n=GetSystemMetrics(SM_CXCURSOR);
        std::vector<uint32_t> pixels(size_t(n)*n,0);
        cursors::rasterize(shape,n,pixels.data());
        return fromPixels(pixels.data(),n,false);
    }
    void init(){
        dot=make(false);blank=make(true);
        for(int i=1;i<cursors::SHAPE_COUNT;i++) shapes[i]=makeShape(cursors::Shape(i));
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
    HCURSOR cursorFor(int id) const {
        if(adaptive) switch(id){
            case 32513: return shapes[cursors::IBEAM];
            case 32515: return shapes[cursors::CROSS];
            case 32642: return shapes[cursors::SIZENWSE];
            case 32643: return shapes[cursors::SIZENESW];
            case 32644: return shapes[cursors::SIZEWE];
            case 32645: return shapes[cursors::SIZENS];
            case 32646: return shapes[cursors::SIZEALL];
            case 32648: return shapes[cursors::NO];
            case 32649: return shapes[cursors::HAND];
        }
        return dot;
    }
    void set(int target){
        if(mode==target)return;
        if(!target){
            if(restoreScheme()){ResetEvent(active);mode=0;}
            return;
        }
        SetEvent(active);mode=target;
        for(int id:{32512,32513,32514,32515,32516,32642,32643,32644,32645,32646,32648,32649,32650,32651}){
            HCURSOR c=CopyCursor(target==2?blank:cursorFor(id));
            check(c && SetSystemCursor(c,id));
        }
    }
    void setAdaptive(bool on){
        if(adaptive==on)return;
        adaptive=on;
        if(mode>0){int m=mode;mode=-1;set(m);}
    }
    ~Laser(){
        set(0);
        if(dot)DestroyCursor(dot);
        if(blank)DestroyCursor(blank);
        for(auto c:shapes) if(c) DestroyCursor(c);
        if(guard)CloseHandle(guard);
        if(active)CloseHandle(active);
    }
};