#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <chrono>
#include <string>
#include <fstream>
#include "graphics.h"
#include "taskbar.h"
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
    double duration=0,plantTime=0,lastWheel=-10;
    bool parked=false;
    double restYaw=-pi/4;

    // Keep the last accepted pointer as a fixed anchor while the cat rests.
    // Motion is integrated in desktop pixels, separately from the pose clock.
    double vx=0,vy=0,movedAt=0,riseDuration=0,riseFrom=0;
    double gait=0,cadence=0,filteredSpeed=0;
    int gaitIndex=0;

    void resetMotion(){
        vx=vy=0;
        gait=filteredSpeed=cadence=phase=0;
        gaitIndex=0;
    }

    void startRise(double quiet,double t){
        if(quiet<.70)return;
        resetMotion();
        wake=t;
        riseFrom=quiet;
        if(quiet>=4.12)riseDuration=.28;
        else if(quiet>=2.3)riseDuration=.16+.18*(quiet-2.3)/2.1;
        else riseDuration=.16*std::min(1.,(quiet-.70)/.40);
    }
    // Stand up on the same spot, starting at the current resting posture.
    void drawRise(double t,double scale){
        const double left=std::max(0.,riseDuration-(t-wake));
        Clip clip=black_sitDown;
        double progress=left/.16;
        if(riseFrom>=4.12){
            clip=black_wake;
            progress=1-left/riseDuration;
        }else if(left>.16){
            clip=black_lieDown;
            progress=(left-.16)/.18;
        }
        int id=frame(clip,-pi/4,progress)+(orange?coatOffset:0);
        cat.show(atlas,id,scale/bakeScale,x,y);
        movedAt=t;
    }

    // Use logical pixels for the chase profile. Smooth ramps leave nearby
    // motion unchanged and add a second gear on very wide desktops.
    static double ramp(double distance,double begin,double end){
        const double a=std::clamp((distance-begin)/(end-begin),0.,1.);
        return a*a*(3.-2.*a);
    }
    static double farChase(double distance){return ramp(distance,180.,640.);}

    // The distance to the pointer determines when to brake. Neither an idle
    // timer's long step nor a faraway pointer can produce a one-frame leap.
    double pursue(double tx,double ty,double dt,double turn){
        const double dx=tx-x,dy=ty-y;
        const double remaining=std::hypot(dx,dy);
        const double distance=remaining/dpi;
        const double boost=farChase(distance);
        const double wide=ramp(distance,1850.,3400.);
        const double top=(1440.+4240.*boost+1780.*wide)*dpi;
        const double maxAccel=(5200.+36200.*boost+9700.*wide)*dpi;
        // Carry the braking authority through a rapid direction change, even
        // if the pointer suddenly comes back into the near zone.
        const double fast=std::clamp((std::hypot(vx,vy)/dpi-1440.)/1600.,0.,1.);
        const double maxBrake=(9300.+60100.*std::max(boost,fast)+13000.*wide)*dpi;
        if(remaining<.45){x=tx;y=ty;vx=vy=0;return 0;}
        const double align=.16+.84*std::max(0.,std::cos(turn));
        const double target=std::min({top*align,remaining*(9.5+2.2*boost),std::sqrt(1.6*maxBrake*remaining)});
        double dvx=dx/remaining*target-vx,dvy=dy/remaining*target-vy;
        const double limit=(vx*dvx+vy*dvy<0 ? maxBrake : maxAccel)*dt;
        const double gain=std::min(1.,limit/std::max(1e-8,std::hypot(dvx,dvy)));
        vx+=gain*dvx;vy+=gain*dvy;
        if((dx*vx+dy*vy)*dt>=remaining*remaining){
            x=tx;y=ty;vx=vy=0;
            return remaining/dt;
        }
        x+=vx*dt;y+=vy*dt;
        return std::hypot(vx,vy);
    }

    // All direction and gait variants share a single normalized stride phase.
    // A damped speed estimate and separated thresholds avoid clip chatter.
    void stepGait(double speed,double dt){
        filteredSpeed+=(speed-filteredSpeed)*(1-std::exp(-dt/.043));
        const double u=filteredSpeed;
        double demand=0;
        if(u>8) demand=std::min(2.,(u-8)/36.);
        if(u>155) demand=2+5*std::clamp((u-155.)/405.,0.,1.);
        gait+=std::clamp(demand-gait,-dt*31.,dt*31.);
        while(gaitIndex<7 && gait>gaitIndex+.60)++gaitIndex;
        while(gaitIndex>0 && gait<gaitIndex-.60)--gaitIndex;
        const double sprint=ramp(std::hypot(vx,vy)/dpi,1440.,4000.);
        const double rate=u<140 ? std::min(u/40.,3.5)
                               : 3.5+2.05*(1-std::exp(-(u-140.)/880.))+.95*sprint
                               +.50*ramp(std::hypot(vx,vy)/dpi,3950.,5680.);
        cadence+=(rate-cadence)*(1-std::exp(-dt/.042));
        if(gaitIndex)phase=std::fmod(phase+dt*cadence,1.);
    }
    Clip strideClip()const{
        static constexpr Clip stages[]={black_idle,black_step,black_walk,
            black_jog1,black_jog2,black_jog3,black_jog4,black_run};
        if(gaitIndex<=1 && gait<.87)return black_softStep;
        return stages[gaitIndex];
    }

    void play(Clip clip,double seconds,double t){
        if(drag)return;
        // A click at rest should not re-aim the whole body at the pointer.
        if(positioned && t-std::max(lastMove,movedAt)>.30)parked=true;
        action=clip;duration=seconds;actionTime=movedAt=t;wake=-10;riseDuration=0;
    }
    void scroll(double t){
        if(drag)return;
        lastWheel=t;
        if(duration>0 && action.first==black_roll.first)return;
        play(black_roll,.64,t);
    }
    bool releasing()const{
        return duration>0 && (action.first==black_unpushL.first || action.first==black_unpushR.first);
    }
    void advanceAction(double t){
        if(duration<=0)return;
        // Rest starts only after the last recovery frame, including for a
        // long spin. A continuing scroll can complete another full rotation.
        movedAt=t;
        if(t-actionTime<duration)return;
        if(action.first==black_roll.first){
            if(t-lastWheel<.085)actionTime=t;
            else play(black_unroll,.19,t);
            return;
        }
        if(action.dirs==1)angle=-pi/4;
        duration=0;
        // Continue the same physical trajectory but ease into the visible
        // stride from the planted paws at the end of the action.
        gait=0;gaitIndex=0;
        if(t-lastMove>.045 && std::hypot(x-last.x,y-last.y)<90*dpi*size/100.
            && std::hypot(vx,vy)<120*dpi){
            parked=true;
            resetMotion();
        }
    }
    void beginPush(double t){
        if(drag)return;
        resetMotion();riseDuration=0;
        parked=false;drag=true;lastMove=t;pushPhase=0;
        duration=0;wake=-10;turns=direction=0;travel=0;
    }
    void endPush(double t){
        if(!drag)return;
        drag=false;movedAt=t;resetMotion();
        // Finish the current half step, then retract from that exact stance.
        const double plant=std::ceil(pushPhase*2.)*.5;
        plantTime=(plant-pushPhase)/5.;
        play(plant==.5?black_unpushR:black_unpushL,plantTime+.16,t);
        parked=t-lastMove>.07 && std::hypot(x-last.x,y-last.y)<65*dpi*size/100.;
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
            resetMotion();movedAt=t;riseDuration=0;parked=false;
        }
        advanceAction(t);
        const double before=t-std::max(movedAt,lastMove);
        const bool resting=!drag && (parked || before>=.30) && duration<=0;
        if(resting && std::hypot(p.x-last.x,p.y-last.y)<=8*dpi)p=last;
        double dx=p.x-last.x,dy=p.y-last.y;
        if(dx||dy){
            parked=false;
            if(resting)startRise(before,t);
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
                    if(turns>=6 && duration<=0 && t-actionTime>2){
                        play(black_spinFall,2.2,t);turns=0;
                    }
                }
            }
        }
        last=p;
        if(!drag && t-wake<riseDuration){
            // A distant target shortens the wake-up without skipping its first pose.
            if(t>wake && riseFrom>=4.12)
                wake-=std::min(dt,.025)*1.10*farChase(std::hypot(p.x-x,p.y-y)/dpi);
            drawRise(t,s);
            return 1./activeHz;
        }
        // A mouse event can arrive after a 100 ms sleep timer interval.
        // Never count the time spent asleep as time spent running.
        dt=std::min(dt,resting ? 1./activeHz : 1./35);
        const double pointerQuiet=t-lastMove;
        double quiet=t-std::max(movedAt,lastMove);
        const double ax=p.x-x,ay=p.y-y;
        const bool settled=quiet>=.30 && !drag;
        double desired=angle;
        if(!parked && std::hypot(ax,ay)>6*s)desired=std::atan2(ax,ay/(drag?.55:.42));
        const double turn=std::remainder(desired-angle,tau);
        if(settled){
            // Ease back along the short arc before sitting, with feet anchored.
            angle=std::remainder(restYaw+std::remainder(-pi/4-restYaw,tau)*ramp(quiet,.30,.67),tau);
        }else{
            const double turnLimit=(drag ? 14. : 17.+5.*farChase(std::hypot(ax,ay)/dpi))*dt;
            angle=std::remainder(angle+std::clamp(turn,-turnLimit,turnLimit),tau);
            restYaw=angle;
        }
        // The stand-off point is based on the approach line, independent
        // of the gradual rotation of the drawing.
        const double reach=drag?1.:(releasing()?1.-ramp(t-actionTime,plantTime,duration):0.);
        const double face=drag?angle:desired, gap=(36+12*reach)*s;
        const double tx=std::clamp(p.x-gap*std::sin(face),area.left+32*s,area.right-32*s);
        const double ty=std::clamp(p.y-gap*.42*std::cos(face),area.top+80*s,area.bottom-29*s);
        Clip clip=black_idle;
        double progress=std::min(quiet,.69)/4.,hz=activeHz;
        if(!drag && !settled && !parked){
            const double travelSpeed=pursue(tx,ty,dt,turn);
            stepGait(travelSpeed/s,dt);
            if(travelSpeed>0 || gaitIndex>0 || gait>.12){
                movedAt=t;
                progress=quiet=0;
            }
        }
        if(drag){
            clip=black_stretch;
            // Use the cat's actual travel per second, independent of DPI
            // and refresh rate, instead of using the distance to the target.
            const double follow=1-std::exp(-dt*28);
            const double velocity=std::hypot(tx-x,ty-y)*follow/(s*dt);
            x+=(tx-x)*follow;y+=(ty-y)*follow;
            if(pointerQuiet<.07 || velocity>30){
                const double pushCadence=1.45+3.1*velocity/(velocity+480.);
                pushPhase=std::fmod(pushPhase+dt*pushCadence,1.);
            }else{
                // Finish the current half step before stopping on both paws.
                const double plant=std::ceil(pushPhase*2.)*.5;
                pushPhase=std::fmod(std::min(plant,pushPhase+dt*3.),1.);
                if(pointerQuiet>.30)hz=15;
            }
            progress=pushPhase;
        }else if(duration>0){
            const double elapsed=t-actionTime;
            if(releasing() && elapsed<plantTime){
                clip=black_stretch;progress=pushPhase+5.*elapsed;
            }else{
                const double lead=releasing()?plantTime:0.;
                clip=action;progress=(elapsed-lead)/(duration-lead);
            }
        }else if(gaitIndex || gait>.12){
            clip=strideClip();progress=phase;
        }else if(quiet>=4.4){
            clip=black_sleep;progress=std::fmod((quiet-4.4)/3.6,1.);hz=10;
        }else if(quiet>=2.3){
            clip=black_lieDown;progress=(quiet-2.3)/2.1;hz=42;
        }else if(quiet>=1.1){
            clip=black_sit;progress=(quiet-1.1)/4;hz=12;
        }else if(quiet>=.70){
            clip=black_sitDown;progress=(quiet-.70)/.40;hz=60;
        }else if(quiet>.67)hz=30;
        int id=frame(clip,angle,progress)+(orange?coatOffset:0);
        cat.show(atlas,id,s/bakeScale,x,y);
        return 1/std::min(hz,double(activeHz));
    }
};

struct App {
    Pet pet;
    Taskbars bars;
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
        bars.nextCheck=0;
        double t=now();
        if(f&RI_MOUSE_LEFT_BUTTON_DOWN){
            held=GetCursorPos(&down)!=FALSE;
            pet.play(black_pawLeft,.42,t);
        }
        if(f&RI_MOUSE_LEFT_BUTTON_UP){held=false;pet.endPush(t);}
        if(f&RI_MOUSE_RIGHT_BUTTON_DOWN)pet.play(black_pawRight,.42,t);
        if(f&RI_MOUSE_MIDDLE_BUTTON_DOWN)pet.play(black_pawBoth,.52,t);
        if(f&(RI_MOUSE_WHEEL|RI_MOUSE_HWHEEL))pet.scroll(t);
    }
    static LRESULT CALLBACK proc(HWND w,UINT msg,WPARAM wp,LPARAM lp){
        auto self=reinterpret_cast<App*>(GetWindowLongPtr(w,GWLP_USERDATA));
        if(self)try{
            if(msg==WM_INPUT)self->input(reinterpret_cast<HRAWINPUT>(lp));
            if(w==self->control && (msg==WM_DISPLAYCHANGE || msg==WM_DPICHANGED)){
                self->pet.desktop.screens.clear();
                self->bars.refresh();
            }
            if(w==self->control && msg==WM_SETTINGCHANGE && wp==SPI_SETWORKAREA)
                self->bars.refresh();
            if(msg==WM_APP+1){
                if(lp==WM_RBUTTONUP)self->menu();
                if(lp==WM_LBUTTONDBLCLK)self->pause();
            }
            if(w==self->control && msg==self->taskbar && !self->benchmark){
                self->bars.refresh();
                Shell_NotifyIcon(NIM_ADD,&self->tray);
            }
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
        bars.refresh();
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
                        if(u>=8&&pet.actionTime<start+8)pet.scroll(t);
                    }else{
                        if(held && !(GetAsyncKeyState(VK_LBUTTON)&0x8000)){
                            held=false;pet.endPush(t);
                        }
                        if(held && !pet.drag && std::hypot(p.x-down.x,p.y-down.y)>=3)pet.beginPush(t);
                    }
                    double dt=std::clamp(t-last,.001,.1);
                    double period=pet.render(p,t,dt);
                    if(!benchmark)bars.keepVisible(pet.cat.hwnd,t);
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
