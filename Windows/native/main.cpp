#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <chrono>
#include <string>
#include <vector>
#include <fstream>
extern "C"{
#include <hidsdi.h>
#include <hidpi.h>
}
#include "graphics.h"
#include "laser.h"

constexpr double pi=3.141592653589793, tau=2*pi, interval=1./60;
double now(){
    using namespace std::chrono;
    static auto start=steady_clock::now();
    return duration<double>(steady_clock::now()-start).count();
}
struct Pet {
    Atlas atlas;
    Layer cat,yarn;
    HMONITOR screen=nullptr;
    RECT area{};
    double dpi=1,x=0,y=0,angle=-pi/4,phase=0,lastMove=0,actionTime=-10;
    double ballX=0,ballY=0,vx=0,vy=0,spin=0,released=-10,wake=-10;
    double lastTurn=-10;
    int direction=0,turns=0;
    int size=78;
    bool orange=false,drag=false;
    POINT last{};
    Clip action{};
    double duration=0;

    void play(Clip clip,double seconds,double t){
        action=clip;duration=seconds;actionTime=t;lastMove=t;wake=-10;
    }
    void drop(double t){
        if(!drag)return;
        drag=false; released=t; lastMove=t;
    }
    static int frame(Clip c,double yaw,double progress){
        int d=(int(std::round(yaw*c.dirs/tau))%c.dirs+c.dirs)%c.dirs;
        return c.first+d*c.count+std::clamp(int(progress*c.count),0,c.count-1);
    }
    double render(POINT p,double t,double dt){
        auto monitor=MonitorFromPoint(p,MONITOR_DEFAULTTONEAREST);
        bool changed=monitor!=screen;
        if(changed){
            screen=monitor;
            MONITORINFO info{};info.cbSize=sizeof(info);
            GetMonitorInfo(screen,&info);area=info.rcMonitor;
            UINT a=96,b=96;GetDpiForMonitor(screen,MDT_EFFECTIVE_DPI,&a,&b);
            dpi=a/96.;
        }
        double s=dpi*size/100.;
        if(changed){
            x=p.x+36*s;y=p.y-10*s;last=p;lastMove=t;
            released=-10;vx=vy=0;
        }
        double dx=p.x-last.x,dy=p.y-last.y;
        if(dx||dy){
            if(t-lastMove>4.4)wake=t;
            lastMove=t;
            if(!drag && std::abs(dx)>6*dpi){
                int sign=dx>0?1:-1;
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
        if(quiet>.35&&!drag)desired=-pi/4;
        angle=std::remainder(angle+std::clamp(std::remainder(desired-angle,tau),-14*dt,14*dt),tau);
        double gap=(drag?48:36)*s;
        double tx=p.x-gap*std::sin(angle),ty=p.y-gap*.42*std::cos(angle);
        tx=std::clamp(tx,area.left+32*s,area.right-32*s);
        ty=std::clamp(ty,area.top+80*s,area.bottom-12*s);
        double speed=std::hypot(tx-x,ty-y)/s;
        double follow=1-std::exp(-dt*(drag?28:15));
        x+=(tx-x)*follow;y+=(ty-y)*follow;
        if(speed<.3){x=tx;y=ty;}
        Clip clip=black_idle;
        double progress=std::fmod(t/4,1.),hz=60;
        if(drag){
            clip=black_stretch;progress=std::fmod(t/2.8,1.);
        }else if(t-actionTime<duration){
            clip=action;progress=(t-actionTime)/duration;
        }else if(t-wake<.32 && speed<45){
            clip=black_wake;progress=(t-wake)/.32;
        }else if(quiet>=4.4){
            clip=black_sleep;progress=std::fmod((quiet-4.4)/3.6,1.);hz=10;
        }else if(quiet>=2.3){
            clip=black_lieDown;progress=(quiet-2.3)/2.1;hz=20;
        }else if(quiet>=1.1){
            clip=black_sit;progress=(quiet-1.1)/4;hz=12;
        }else if(speed>2.5){
            clip=speed>20?black_run:black_walk;
            phase=std::fmod(phase+dt*(speed>20?2.27:1.39),1.);
            progress=phase;
        }else if(quiet>.85)hz=15;
        int id=frame(clip,angle,progress)+(orange?coatOffset:0);
        cat.show(atlas,id,s/2,x,y);
        if(drag || t-released<.9){
            if(drag){
                vx=std::clamp(.65*vx+.35*dx/dt,-1100*s,1100*s);
                vy=std::clamp(.65*vy+.35*dy/dt,-1100*s,1100*s);
                ballX=p.x;ballY=p.y+16*s;
            }else{
                vx*=std::exp(-5*dt);vy*=std::exp(-5*dt);
                ballX+=vx*dt;ballY+=vy*dt;
            }
            spin=std::fmod(spin+std::hypot(vx,vy)*dt/(tau*17*s),1.);
            int alpha=drag?255:int(255*std::min(1.,(.9-t+released)*2));
            yarn.show(atlas,frame(ball,0,spin),s/2,ballX,ballY,alpha);
            hz=60;
        }else yarn.hide();
        return 1/hz;
    }
};

struct App {
    Pet pet;
    Laser laser;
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
            laser.set(0);pet.cat.hide();pet.yarn.hide();
            CancelWaitableTimer(timer);
        }else{
            pet.screen=nullptr;dirty=true;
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
        add(3,paused?L"恢复猫猫光标":L"暂停并恢复系统指针");add(4,L"退出");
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
    // Touchpad scrolling does not always reach us as mouse input: for some
    // apps (豆包) Windows turns a two-finger scroll into "high precision wheel"
    // raw input, but pointer-aware apps (Chrome, Firefox, WorkBuddy/Electron)
    // consume it as WM_POINTERWHEEL and emit no wheel raw event at all. The
    // Windows Precision Touchpad HID collection (usage 0x0D/0x05) reports the
    // raw finger contacts globally, so read those directly and turn
    // two-finger swipes into the same roll animation.
    struct PtpDev {
        HANDLE h=nullptr;
        std::vector<BYTE> raw;
        PHIDP_PREPARSED_DATA pp=nullptr;
        USHORT links=0;
        double rangeX=0,rangeY=0;
    };
    std::vector<PtpDev> ptp;
    bool ptpTrack=false;
    double ptpPrevX=0,ptpPrevY=0,ptpAccX=0,ptpAccY=0,ptpAccT=-1,ptpLast=-10;
    PtpDev* ptpDevice(HANDLE h){
        for(auto& d:ptp)if(d.h==h)return d.pp?&d:nullptr;
        PtpDev d;d.h=h;
        UINT sz=0;
        if(GetRawInputDeviceInfoW(h,RIDI_PREPARSEDDATA,nullptr,&sz)!=UINT(-1)&&sz){
            d.raw.resize(sz);
            if(GetRawInputDeviceInfoW(h,RIDI_PREPARSEDDATA,d.raw.data(),&sz)!=UINT(-1)){
                d.pp=reinterpret_cast<PHIDP_PREPARSED_DATA>(d.raw.data());
                HIDP_CAPS caps{};
                if(HidP_GetCaps(d.pp,&caps)!=HIDP_STATUS_SUCCESS||caps.UsagePage!=0x0D||caps.Usage!=0x05){
                    d.pp=nullptr;
                }else{
                    d.links=caps.NumberLinkCollectionNodes;
                    USHORT n=caps.NumberInputValueCaps;
                    std::vector<HIDP_VALUE_CAPS> vc(n?n:1);
                    if(n&&HidP_GetValueCaps(HidP_Input,vc.data(),&n,d.pp)==HIDP_STATUS_SUCCESS)
                        for(USHORT i=0;i<n;i++){
                            if(vc[i].IsRange||vc[i].UsagePage!=0x01)continue;
                            if(vc[i].NotRange.Usage==0x30&&!d.rangeX)d.rangeX=vc[i].LogicalMax;
                            if(vc[i].NotRange.Usage==0x31&&!d.rangeY)d.rangeY=vc[i].LogicalMax;
                        }
                    if(d.rangeX<=0)d.rangeX=4096;
                    if(d.rangeY<=0)d.rangeY=4096;
                }
            }
        }
        ptp.push_back(std::move(d));
        return ptp.back().pp?&ptp.back():nullptr;
    }
    void touchInput(const RAWINPUT* ri){
        const auto& hd=ri->data.hid;
        if(!hd.dwSizeHid||!hd.dwCount)return;
        PtpDev* d=ptpDevice(ri->header.hDevice);
        if(!d)return;
        double t=now();
        for(DWORD c=0;c<hd.dwCount;c++){
            const BYTE* report=hd.bRawData+c*hd.dwSizeHid;
            double sx=0,sy=0;int n=0;
            for(USHORT link=1;link<d->links&&n<16;link++){
                USHORT us[16];ULONG un=16;
                if(HidP_GetUsages(HidP_Input,0x0D,link,us,&un,d->pp,(PCHAR)report,hd.dwSizeHid)!=HIDP_STATUS_SUCCESS)continue;
                bool tip=false;
                for(ULONG k=0;k<un;k++)if(us[k]==0x42)tip=true;
                if(!tip)continue;
                ULONG x=0,y=0;
                if(HidP_GetUsageValue(HidP_Input,0x01,link,0x30,&x,d->pp,(PCHAR)report,hd.dwSizeHid)!=HIDP_STATUS_SUCCESS)continue;
                if(HidP_GetUsageValue(HidP_Input,0x01,link,0x31,&y,d->pp,(PCHAR)report,hd.dwSizeHid)!=HIDP_STATUS_SUCCESS)continue;
                sx+=x;sy+=y;n++;
            }
            if(n!=2){ptpTrack=false;ptpAccX=ptpAccY=0;continue;}
            double cx=sx/2,cy=sy/2;
            if(ptpTrack&&t-ptpLast<.12){
                double dx=(cx-ptpPrevX)/d->rangeX,dy=(cy-ptpPrevY)/d->rangeY;
                // Ignore implausible single-frame jumps (contact re-ordering).
                if(std::fabs(dx)<.25&&std::fabs(dy)<.25){ptpAccX+=dx;ptpAccY+=dy;}
            }else{
                ptpAccX=ptpAccY=0;ptpAccT=t;
            }
            ptpTrack=true;ptpPrevX=cx;ptpPrevY=cy;ptpLast=t;
            // Only count motion within a half-second window so slow drift of
            // resting fingers cannot accumulate into a scroll.
            if(t-ptpAccT>.5){ptpAccX=ptpAccY=0;ptpAccT=t;}
            // ~4% of the touchpad span: a real swipe reaches it within a few
            // frames while ghost edge contacts stay below 2%.
            constexpr double threshold=.04;
            if(std::fabs(ptpAccY)>=threshold||std::fabs(ptpAccX)>=threshold){
                ptpAccX=ptpAccY=0;ptpAccT=t;
                if(pet.action.first!=black_roll.first||t-pet.actionTime>=.64){
                    pet.play(black_roll,.64,t);dirty=true;
                }
            }
        }
    }
    std::vector<BYTE> rawbuf;
    void input(HRAWINPUT h){
        if(paused||benchmark)return;
        UINT len=0;
        GetRawInputData(h,RID_INPUT,nullptr,&len,sizeof(RAWINPUTHEADER));
        if(len<sizeof(RAWINPUT))len=sizeof(RAWINPUT);
        if(rawbuf.size()<len)rawbuf.resize(len);
        if(GetRawInputData(h,RID_INPUT,rawbuf.data(),&len,sizeof(RAWINPUTHEADER))==UINT(-1))return;
        auto* ri=reinterpret_cast<RAWINPUT*>(rawbuf.data());
        if(ri->header.dwType==RIM_TYPEHID){touchInput(ri);return;}
        auto& m=ri->data.mouse;
        auto f=m.usButtonFlags;
        if(!f&&!m.lLastX&&!m.lLastY)return;
        dirty=true;
        if(!f)return;
        double t=now();
        if(f&RI_MOUSE_LEFT_BUTTON_DOWN){
            GetCursorPos(&down);held=true;pet.play(black_pawLeft,.42,t);
        }
        if(f&RI_MOUSE_LEFT_BUTTON_UP){held=false;pet.drop(t);laser.set(1);}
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
                self->pet.screen=nullptr;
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
        pet.cat.hwnd=window(overlay);pet.yarn.hwnd=window(overlay);
        timer=CreateWaitableTimerEx(nullptr,nullptr,CREATE_WAITABLE_TIMER_HIGH_RESOLUTION,TIMER_ALL_ACCESS);
        if(!timer)timer=CreateWaitableTimer(nullptr,FALSE,nullptr);
        check(timer!=nullptr);
        wchar_t folder[MAX_PATH]{};
        GetEnvironmentVariable(L"LOCALAPPDATA",folder,MAX_PATH);
        prefs=std::wstring(folder)+L"\\CatCursor";
        CreateDirectory(prefs.c_str(),nullptr);prefs+=L"\\preferences.txt";
        settings(false);
        if(benchmark)return;
        laser.init();
        RAWINPUTDEVICE mouse{1,2,RIDEV_INPUTSINK,control};
        check(RegisterRawInputDevices(&mouse,1,sizeof(mouse))!=FALSE);
        // Precision touchpad contacts (usage 0x0D/0x05), best effort: systems
        // without such a device simply never deliver these reports.
        RAWINPUTDEVICE touchpad{0x0D,0x05,RIDEV_INPUTSINK,control};
        RegisterRawInputDevices(&touchpad,1,sizeof(touchpad));
        tray.cbSize=sizeof(tray);tray.hWnd=control;tray.uID=1;
        tray.uFlags=NIF_MESSAGE|NIF_ICON|NIF_TIP;tray.uCallbackMessage=WM_APP+1;
        tray.hIcon=LoadIcon(instance,MAKEINTRESOURCE(101));
        wcscpy_s(tray.szTip,L"猫猫光标");
        check(Shell_NotifyIcon(NIM_ADD,&tray)!=FALSE);
    }
    ~App(){
        laser.set(0);
        if(tray.hWnd)Shell_NotifyIcon(NIM_DELETE,&tray);
        if(timer)CloseHandle(timer);
        for(auto w:{pet.cat.hwnd,pet.yarn.hwnd,control})if(w)DestroyWindow(w);
    }
    void run(){
        double last=-1,deadline=0,armed=-1,report=0,shortest=1;
        int frames=0,total=0;
        HANDLE waits[]{timer,laser.guard};
        int count=benchmark?1:2;
        double start=now();
        while(!quit){
            MSG msg;
            for(int i=0;i<64 && PeekMessage(&msg,nullptr,0,0,PM_REMOVE);++i){
                TranslateMessage(&msg);DispatchMessage(&msg);
            }
            if(quit)break;
            double t=now();
            if(!paused){
                if(dirty){deadline=std::min(deadline,last+interval);dirty=false;}
                if(t>=deadline && t-last>=interval){
                    POINT p=pet.last;GetCursorPos(&p);
                    if(benchmark){
                        double u=t-start;
                        if(u>=10){
                            std::ofstream out("benchmark.txt");
                            out<<"seconds "<<u<<" frames "<<total<<" fps "<<total/u<<" minimum_interval_ms "<<shortest*1000<<"\n";
                            check(shortest>=interval && total>0);break;
                        }
                        p={LONG(700+350*sin(u*4)),LONG(600+210*sin(u*6))};
                        pet.drag=u>=3&&u<6;
                        if(u>=6&&pet.released<0)pet.released=t;
                        pet.orange=u>=7;
                        if(u>=8&&pet.actionTime<0)pet.play(black_roll,.64,t);
                    }else{
                        if(held && !(GetAsyncKeyState(VK_LBUTTON)&0x8000)){
                            held=false;pet.drop(t);
                        }
                        if(held && std::hypot(p.x-down.x,p.y-down.y)>=3)pet.drag=true;
                    }
                    double dt=std::clamp(t-last,.001,.1);
                    double period=pet.render(p,t,dt);
                    if(!benchmark)laser.set(pet.drag?2:1);
                    if(total)shortest=std::min(shortest,t-last);
                    ++total;++frames;last=t;deadline=t+std::max(interval,period);
                    if(!benchmark&&t-report>=2){
                        fps=frames/(t-report);frames=0;report=t;
                        swprintf_s(tray.szTip,L"猫猫光标 · %.1f FPS",fps);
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
            DWORD result=MsgWaitForMultipleObjectsEx(count,waits,INFINITE,QS_ALLINPUT,MWMO_INPUTAVAILABLE);
            if(result==WAIT_OBJECT_0)armed=-1;
            check(result!=WAIT_FAILED && (benchmark || result!=WAIT_OBJECT_0+1));
        }
        check(!failed);
    }
};

int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,LPWSTR args,int){
    if(!wcsncmp(args,L"--guard ",8))return guardMain(args);
    if(!wcscmp(args,L"--restore"))return restoreScheme()?0:1;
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
        if(!*args)MessageBox(nullptr,L"猫猫光标运行失败，已尝试恢复系统指针。",L"猫猫光标",MB_ICONERROR);
    }
    CoUninitialize();CloseHandle(single);return code;
}
