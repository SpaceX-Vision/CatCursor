#pragma once
#include <windows.h>
#include <vector>

// Explorer can promote its own topmost taskbar after a click. Keep the cat
// above the bar only where they overlap, without activating the overlay.
struct Taskbars {
    struct Bar { HWND window; RECT bounds{}; bool intersecting=false; };
    std::vector<Bar> bars;
    double nextCheck=0;

    void refresh(){
        bars.clear();
        if(HWND main=FindWindowW(L"Shell_TrayWnd",nullptr))bars.push_back({main});
        HWND secondary=nullptr;
        while((secondary=FindWindowExW(nullptr,secondary,L"Shell_SecondaryTrayWnd",nullptr)))
            bars.push_back({secondary});
        nextCheck=0;
    }
    static bool above(HWND bar,HWND cat){
        // Limit traversal in case windows are being reordered concurrently.
        HWND w=cat;
        for(int i=0;i<512 && (w=GetWindow(w,GW_HWNDPREV));++i)
            if(w==bar)return true;
        return false;
    }
    void keepVisible(HWND cat,double t){
        const bool update=t>=nextCheck;
        if(update)nextCheck=t+.080;
        RECT box{};
        if(bars.empty() || !GetWindowRect(cat,&box))return;
        for(auto& bar:bars){
            // A hidden taskbar can slide back in without a display change.
            if(update && (!IsWindowVisible(bar.window) || !GetWindowRect(bar.window,&bar.bounds)))
                bar.bounds={};
            RECT overlap{};
            const bool intersects=IntersectRect(&overlap,&box,&bar.bounds)!=FALSE;
            const bool check=intersects && (!bar.intersecting || update);
            bar.intersecting=intersects;
            if(check && above(bar.window,cat)){
                SetWindowPos(cat,HWND_TOPMOST,0,0,0,0,
                    SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_NOOWNERZORDER);
                break;
            }
        }
    }
};
