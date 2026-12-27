#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <chrono>
#include <string>
#include <fstream>
#include "graphics.h"
#include <vector>

constexpr double pi=3.141592653589793, tau=2*pi;
constexpr int maxHz = 200;
// Cache the desktop's physical rectangles and timing. Mouse coordinates are
// global, so crossing an internal edge does not start a new animation.
struct Desktop {
    struct Display {
        HMONITOR id;
        RECT bounds;
        double scale;
        int hz;
    };
    std::vector<Display> screens;

    static BOOL CALLBACK collect(HMONITOR id,HDC,LPRECT rect,LPARAM context){
        auto* desktop=reinterpret_cast<Desktop*>(context);
        try { desktop->screens.push_back({id,*rect,1.,maxHz}); }
        catch(...){return FALSE;}
        return TRUE;
    }
    void refresh(){
        screens.clear();
        check(EnumDisplayMonitors(nullptr,nullptr,collect,reinterpret_cast<LPARAM>(this))
              && !screens.empty());
        for(auto& d:screens){
            MONITORINFOEX info{};
            info.cbSize=sizeof(info);
            if(!GetMonitorInfo(d.id,&info))continue;
            UINT x=96,y=96;
            if(SUCCEEDED(GetDpiForMonitor(d.id,MDT_EFFECTIVE_DPI,&x,&y)) && x)
                d.scale=x/96.;
            DEVMODE mode{};
            mode.dmSize=sizeof(mode);
            if(EnumDisplaySettings(info.szDevice,ENUM_CURRENT_SETTINGS,&mode)
               && mode.dmDisplayFrequency>1)
                d.hz=std::clamp(int(mode.dmDisplayFrequency),24,maxHz);
        }
    }
    const Display* containing(POINT p)const{
        for(const auto& d:screens)if(PtInRect(&d.bounds,p))return &d;
        return nullptr;
    }
    const Display& at(POINT p)const{
        if(auto* d=containing(p))return *d;
        auto nearest=MonitorFromPoint(p,MONITOR_DEFAULTTONEAREST);
        for(const auto& d:screens)if(d.id==nearest)return d;
        return screens.front();
    }
    // Expand only through touching monitors at this row/column. A virtual
    // bounding box alone would let the cat run into gaps on offset displays.
    RECT reachable(const Display& here,POINT p)const{
        RECT span=here.bounds;
        for(size_t pass=1;pass<screens.size();++pass){
            const RECT prev=span;
            for(const auto& d:screens){
                const auto& r=d.bounds;
                if(p.y>=r.top && p.y<r.bottom){
                    if(r.right==span.left)span.left=r.left;
                    if(r.left==span.right)span.right=r.right;
                }
                if(p.x>=r.left && p.x<r.right){
                    if(r.bottom==span.top)span.top=r.top;
                    if(r.top==span.bottom)span.bottom=r.bottom;
                }
            }
            if(EqualRect(&span,&prev))break;
        }
        return span;
    }
};
double now(){
    using namespace std::chrono;
    static auto start=steady_clock::now();
    return duration<double>(steady_clock::now()-start).count();
}
struct Pet {
    Atlas atlas;
    Layer cat;
    Desktop desktop;
    bool positioned=false;
    double dpi=1,x=0,y=0,angle=-pi/4,phase=0,lastMove=0,actionTime=-10;
    double wake=-10;
    double lastTurn=-10, travel=0, pushPhase=0;
    int activeHz=maxHz;
    int direction=0,turns=0;
    int size=78;
    bool orange=false,drag=false;
    POINT last{};
    Clip action{};
    double duration=0;

    void play(Clip clip,double seconds,double t){
        action=clip;duration=seconds;actionTime=t;lastMove=t;wake=-10;
    }
    void beginPush(double t){
        if(drag)return;
        drag=true;lastMove=t;pushPhase=0;
        duration=0;wake=-10;turns=direction=0;travel=0;
    }
    void endPush(double t){
        if(!drag)return;
        drag=false;lastMove=t;duration=0;
    }
    static int frame(Clip c,double yaw,double progress){
        int d=(int(std::round(yaw*c.dirs/tau))%c.dirs+c.dirs)%c.dirs;
        return c.first+d*c.count+std::clamp(int(progress*c.count),0,c.count-1);
    }
    double render(POINT p,double t,double dt){
        const bool refresh=desktop.screens.empty();
        if(refresh)desktop.refresh();
        const auto& display=desktop.at(p);
        const RECT area=desktop.reachable(display,p);
        activeHz=display.hz;
        dpi=display.scale;
        double s=dpi*size/100.;
        // Preserve position, direction, and gait at a seam. Only initialize
        // on launch, resume, or if the previous surface has disappeared.
        if(!positioned || (refresh && !desktop.containing(last))){
            positioned=true;
            x=p.x+36*s;y=p.y-10*s;last=p;lastMove=t;
            travel=0;
            turns=direction=0;
        }
        double dx=p.x-last.x,dy=p.y-last.y;
        if(dx||dy){
            if(t-lastMove>4.4)wake=t;
            if(t-lastMove>.19 || drag)travel=0;
            lastMove=t;
            // Integrate motion across the shorter samples on high-refresh displays.
            if(!drag && dx!=0)travel=(travel*dx<0?0:travel)+dx;
            if(!drag && std::abs(travel)>6*dpi){
                int sign=travel>0?1:-1;
                travel=0;
                if(sign!=direction){
                    turns=t-lastTurn<.19?turns+1:1;
                    direction=sign;lastTurn=t;
                    if(turns>=6 && t-actionTime>2){
                        play(black_spinFall,2.2,t);turns=0;
                    }
                }
            }
        }
        last=p;
        double quiet=t-lastMove;
        double ax=p.x-x,ay=p.y-y;
        double dist=std::hypot(ax,ay);
        double desired=angle;
        if(dist>6*s)desired=std::atan2(ax,ay/.55);
        // Turning for a nap must not orbit the stationary pointer.
        const bool settled=quiet>=.30 && !drag;
        if(settled)desired=-pi/4;
        angle=std::remainder(angle+std::clamp(std::remainder(desired-angle,tau),-14*dt,14*dt),tau);
        double gap=(drag?48:36)*s;
        double tx=p.x-gap*std::sin(angle),ty=p.y-gap*.42*std::cos(angle);
        tx=std::clamp(tx,area.left+32*s,area.right-32*s);
        ty=std::clamp(ty,area.top+80*s,area.bottom-12*s);
        if(settled){tx=x;ty=y;}
        double speed=std::hypot(tx-x,ty-y)/s;
        double follow=1-std::exp(-dt*(drag?28:15));
        x+=(tx-x)*follow;y+=(ty-y)*follow;
        if(speed<.3){x=tx;y=ty;}
        Clip clip=black_idle;
        double progress=std::fmod(t/4,1.),hz=activeHz;
        if(drag){
            clip=black_stretch;
            // Use the cat's actual travel per second, independent of DPI
            // and refresh rate, instead of using the distance to the target.
            const double velocity=speed*follow/dt;
            if(quiet<.07 || velocity>30){
                const double cadence=1.45+3.1*velocity/(velocity+480.);
                pushPhase=std::fmod(pushPhase+dt*cadence,1.);
            }else{
                // Finish the current half step before stopping on both paws.
                const double plant=std::ceil(pushPhase*2.)*.5;
                pushPhase=std::fmod(std::min(plant,pushPhase+dt*3.),1.);
                if(quiet>.30)hz=15;
            }
            progress=pushPhase;
        }else if(t-actionTime<duration){
            clip=action;progress=(t-actionTime)/duration;
        }else if(t-wake<.32 && speed<45){
            clip=black_wake;progress=(t-wake)/.32;
        }else if(quiet>=4.4){
            clip=black_sleep;progress=std::fmod((quiet-4.4)/3.6,1.);hz=10;
        }else if(quiet>=2.3){
            clip=black_lieDown;progress=(quiet-2.3)/2.1;hz=42;
        }else if(quiet>=1.1){
            clip=black_sit;progress=(quiet-1.1)/4;hz=12;
        }else if(quiet>=.70){
            clip=black_sitDown;progress=(quiet-.70)/.40;hz=60;
        }else if(speed>2.5){
            clip=speed>20?black_run:black_walk;
            phase=std::fmod(phase+dt*(speed>20?2.27:1.39),1.);
            progress=phase;
        }else if(quiet>.55)hz=15;
        int id=frame(clip,angle,progress)+(orange?coatOffset:0);
        cat.show(atlas,id,s/bakeScale,x,y);
        return 1/std::min(hz,double(activeHz));
    }
};

struct App {
    Pet pet;
    NOTIFYICONDATA tray{};
    HWND control=nullptr;
    HANDLE timer=nullptr;
    UINT taskbar=RegisterWindowMessage(L"TaskbarCreated");
    bool paused=false,held=false,dirty=true,quit=false,benchmark=false,failed=false;
    POINT down{};
    double fps=0;
    std::wstring prefs;
    void settings(bool save){
        if(save){
            std::ofstream file(prefs.c_str());
            file<<(pet.orange?"orange":"black")<<"\n"<<pet.size<<"\n";
        }else{
            std::ifstream file(prefs.c_str());
            std::string coat;int s;
            if(file>>coat>>s){
                pet.orange=coat=="orange";
                if(s==55||s==78||s==116)pet.size=s;
            }
        }
    }
    void pause(){
        paused=!paused;held=pet.drag=false;
        if(paused){
            wcscpy_s(tray.szTip,L"猫猫光标 · 已暂停");
            Shell_NotifyIcon(NIM_MODIFY,&tray);
            pet.cat.hide();
            CancelWaitableTimer(timer);
        }else{
            pet.positioned=false;pet.desktop.screens.clear();dirty=true;
        }
    }
    void menu(){
        HMENU m=CreatePopupMenu();
        auto add=[&](UINT id,const wchar_t* name,bool on=false){
            AppendMenu(m,MF_STRING|(on?MF_CHECKED:0),id,name);
        };
        add(1,L"黑猫",!pet.orange);add(2,L"橘猫",pet.orange);
        AppendMenu(m,MF_SEPARATOR,0,nullptr);
        add(55,L"小",pet.size==55);add(78,L"中",pet.size==78);add(116,L"大",pet.size==116);
        AppendMenu(m,MF_SEPARATOR,0,nullptr);
        add(3,paused?L"恢复猫猫光标":L"暂停猫猫光标");add(4,L"退出");
        POINT p{};GetCursorPos(&p);SetForegroundWindow(control);
        int id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,control,nullptr);
        DestroyMenu(m);PostMessage(control,WM_NULL,0,0);
        if(id==3)pause();
        if(id==4)quit=true;
        if(id==1||id==2)pet.orange=id==2;
        if(id==55||id==78||id==116)pet.size=id;
        if(id)settings(true);
        dirty=true;
    }
    void input(HRAWINPUT h){
        if(paused||benchmark)return;
        RAWINPUT ri{};UINT len=sizeof(ri);
        if(GetRawInputData(h,RID_INPUT,&ri,&len,sizeof(RAWINPUTHEADER))==UINT(-1))return;
        auto& m=ri.data.mouse;
        auto f=m.usButtonFlags;
        if(!f&&!m.lLastX&&!m.lLastY)return;
        dirty=true;
        if(!f)return;
        double t=now();
        if(f&RI_MOUSE_LEFT_BUTTON_DOWN){
            held=GetCursorPos(&down)!=FALSE;
            pet.play(black_pawLeft,.42,t);
        }
        if(f&RI_MOUSE_LEFT_BUTTON_UP){held=false;pet.endPush(t);}
        if(f&RI_MOUSE_RIGHT_BUTTON_DOWN)pet.play(black_pawRight,.42,t);
        if(f&RI_MOUSE_MIDDLE_BUTTON_DOWN)pet.play(black_pawBoth,.52,t);
        if(f&(RI_MOUSE_WHEEL|RI_MOUSE_HWHEEL)){
            if(pet.action.first!=black_roll.first || t-pet.actionTime>=.64)
                pet.play(black_roll,.64,t);
        }
    }
    static LRESULT CALLBACK proc(HWND w,UINT msg,WPARAM wp,LPARAM lp){
        auto self=reinterpret_cast<App*>(GetWindowLongPtr(w,GWLP_USERDATA));
        if(self)try{
            if(msg==WM_INPUT)self->input(reinterpret_cast<HRAWINPUT>(lp));
            if(msg==WM_DISPLAYCHANGE || (msg==WM_DPICHANGED && w==self->control))
                self->pet.desktop.screens.clear();
            if(msg==WM_APP+1){
                if(lp==WM_RBUTTONUP)self->menu();
                if(lp==WM_LBUTTONDBLCLK)self->pause();
            }
            if(msg==self->taskbar&&!self->benchmark)Shell_NotifyIcon(NIM_ADD,&self->tray);
            if(msg==WM_CLOSE||msg==WM_ENDSESSION){self->quit=true;return 0;}
        }catch(...){self->failed=self->quit=true;}
        return DefWindowProc(w,msg,wp,lp);
    }
    void init(HINSTANCE instance){
        pet.atlas.init();
        WNDCLASS cls{};
        cls.lpfnWndProc=proc;cls.hInstance=instance;cls.lpszClassName=L"CatCursor.Native";
        check(RegisterClass(&cls)!=0);
        auto window=[&](DWORD extra){
            HWND w=CreateWindowEx(WS_EX_TOOLWINDOW|extra,cls.lpszClassName,L"CatCursor",
                WS_POPUP,0,0,1,1,nullptr,nullptr,instance,nullptr);
            check(w!=nullptr);
            SetWindowLongPtr(w,GWLP_USERDATA,reinterpret_cast<LONG_PTR>(this));
            return w;
        };
        control=window(0);
        DWORD overlay=WS_EX_NOACTIVATE|WS_EX_TRANSPARENT|WS_EX_LAYERED|WS_EX_TOPMOST;
        pet.cat.hwnd=window(overlay);
        timer=CreateWaitableTimerEx(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_ALL_ACCESS);
        if(!timer)timer=CreateWaitableTimer(nullptr,FALSE,nullptr);
        check(timer!=nullptr);
        wchar_t folder[MAX_PATH]{};
        GetEnvironmentVariable(L"LOCALAPPDATA",folder,MAX_PATH);
        prefs=std::wstring(folder)+L"\\CatCursor";
        CreateDirectory(prefs.c_str(),nullptr);prefs+=L"\\preferences.txt";
        settings(false);
        if(benchmark)return;
        RAWINPUTDEVICE mouse{1,2,RIDEV_INPUTSINK,control};
        check(RegisterRawInputDevices(&mouse,1,sizeof(mouse))!=FALSE);
        tray.cbSize=sizeof(tray);tray.hWnd=control;tray.uID=1;
        tray.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;tray.uCallbackMessage=WM_APP+1;
        tray.hIcon=LoadIcon(instance,MAKEINTRESOURCE(101));
        wcscpy_s(tray.szTip,L"猫猫光标");
        check(Shell_NotifyIcon(NIM_ADD,&tray)!=FALSE);
    }
    ~App(){
        if(tray.hWnd)Shell_NotifyIcon(NIM_DELETE,&tray);
        if(timer)CloseHandle(timer);
        for(auto w:{pet.cat.hwnd,control})if(w)DestroyWindow(w);
    }
    void run(){
        double last=-1,deadline=0,armed=-1,report=0;
        std::vector<double> gaps;
        if(benchmark)gaps.reserve(10*maxHz);
        int frames=0,total=0;
        double start=now();
        while(!quit){
            MSG msg;
            for(int i=0;i<64 && PeekMessage(&msg,nullptr,0,0,PM_REMOVE);++i){
                TranslateMessage(&msg);DispatchMessage(&msg);
            }
            if(quit)break;
            double t=now();
            if(!paused){
                // Raw input wakes a sleeping cat immediately. A stream of input
                // must not move an already-scheduled frame earlier on every event.
                if(dirty){
                    deadline=std::min(deadline,last+1./pet.activeHz);
                    dirty=false;
                }
                if(t>=deadline){
                    POINT p=pet.last;GetCursorPos(&p);
                    if(benchmark){
                        double u=t-start;
                        if(u>=10){
                            check(!gaps.empty());
                            std::sort(gaps.begin(),gaps.end());
                            std::ofstream out("benchmark.txt");
                            out<<"seconds "<<u<<" frames "<<total<<" fps "<<total/u
                               <<" target_hz "<<pet.activeHz
                               <<" median_ms "<<gaps[gaps.size()/2]
                               <<" p95_ms "<<gaps[gaps.size()*95/100]
                               <<" p99_ms "<<gaps[gaps.size()*99/100]
                               <<" worst_ms "<<gaps.back()<<"\n";
                            break;
                        }
                        p={LONG(700+350*sin(u*4)),LONG(600+210*sin(u*6))};
                        if(u>=3 && u<6)pet.beginPush(t);
                        else if(pet.drag)pet.endPush(t);
                        pet.orange=u>=7;
                        if(u>=8&&pet.actionTime<0)pet.play(black_roll,.64,t);
                    }else{
                        if(held && !(GetAsyncKeyState(VK_LBUTTON)&0x8000)){
                            held=false;pet.endPush(t);
                        }
                        if(held && !pet.drag && std::hypot(p.x-down.x,p.y-down.y)>=3)pet.beginPush(t);
                    }
                    double dt=std::clamp(t-last,.001,.1);
                    double period=pet.render(p,t,dt);
                    if(benchmark && total)gaps.push_back((t-last)*1000);
                    // Keep the clock phase for small timer delays. Skip missed
                    // slots rather than doing a burst after a slow frame.
                    if(!total || t-deadline>period*.35)deadline=t;
                    deadline+=period;
                    ++total;++frames;last=t;
                    if(!benchmark&&t-report>=2){
                        fps=frames/(t-report);frames=0;report=t;
                        swprintf_s(tray.szTip,L"猫猫光标 · %.1f FPS · 移动上限 %d Hz",fps,pet.activeHz);
                        Shell_NotifyIcon(NIM_MODIFY,&tray);
                    }
                }
                // Never catch up with a burst after a missed deadline.
                if(armed!=deadline){
                    LARGE_INTEGER due;
                    due.QuadPart=-std::max(1LL,(long long)std::ceil((deadline-now())*1e7));
                    check(SetWaitableTimer(timer,&due,0,nullptr,nullptr,FALSE)!=FALSE);
                    armed=deadline;
                }
            }else armed=-1;
            DWORD result=MsgWaitForMultipleObjectsEx(1,&timer,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
            if(result==WAIT_OBJECT_0)armed=-1;
            check(result!=WAIT_FAILED);
        }
        check(!failed);
    }
};

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR args,int){
    HANDLE single=CreateMutex(nullptr,FALSE,L"Local\\CatCursor.Windows");
    if(!single||GetLastError()==ERROR_ALREADY_EXISTS)return 2;
    if(FAILED(CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED)))return 1;
    int code=0;
    try{
        App app;
        app.benchmark=!wcscmp(args,L"--benchmark");
        app.init(instance);app.run();
    }catch(...){
        code=1;
        if(!*args)MessageBox(nullptr,L"猫猫光标运行失败。",L"猫猫光标",MB_ICONERROR);
    }
    CoUninitialize();CloseHandle(single);return code;
}
