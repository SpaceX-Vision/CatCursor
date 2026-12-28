#define NOMINMAX
#include <windows.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <chrono>
#include <string>
#include <fstream>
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
    bool orange=false,drag=false,shapes=true,flipped=false;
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
        // While dragging, the pointer keeps its real cursor shape (the I-beam
        // when selecting text), so the yarn ball no longer sits on the pointer.
        // The ball disc (radius 20.4 rig units, centre 15.75 units above the
        // sprite anchor) is pushed back along the pointer-to-cat axis until it
        // clears the same 12 logical px pointer circle that resting frames keep
        // clear, and the cat keeps its original 48-unit reach behind the ball.
        // The cat-to-ball spacing keeps the original elliptical (0.42) squash;
        // only the ball's offset from the pointer is measured as true distance.
        double ex=std::sin(angle),ey=.42*std::cos(angle),el=std::hypot(ex,ey);
        double nx=ex/el,ny=ey/el;
        double ballDist=drag?(20.4*s+12*dpi+1.5):0;
        double bcx=p.x-ballDist*nx,bcy=p.y-ballDist*ny;
        double gap=drag?0:36*s;
        double tx=drag?bcx-48*s*ex:p.x-gap*ex;
        double ty=drag?bcy-48*s*ey:p.y-gap*ey;
        tx=std::clamp(tx,area.left+32*s,area.right-32*s);
        // Paw swipes, rolling, spinning and dragging keep the original close
        // hover; resting/travelling frames keep the pointer circle (12 logical
        // px x DPI) and the top strip (44 logical px x DPI) clear of the sprite.
        bool interactive=drag || t-actionTime<duration;
        if(interactive) ty=std::clamp(ty,area.top+80*s,area.bottom-12*s);
        else ty=std::min(ty,area.bottom-12*s);
        double radius=12*dpi+0.5,minTop=area.top+44*dpi;
        double ntx=tx,nty=ty;
        Clip clip=black_idle;
        double progress=std::fmod(t/4,1.),hz=60,speed=0;
        int id=-1;
        bool movingClip=false;
        double nextPhase=phase;
        for(int pass=0;pass<3;pass++){
            if(!interactive && id>=0){
                auto& fb=atlas.get(id,s/2);
                if(!fb.edge.empty())
                    constrainAnchor(p.x,p.y,ntx,nty,fb.edge.data(),fb.edge.size(),fb.top,radius,minTop);
            }
            speed=std::hypot(ntx-x,nty-y)/s;
            clip=black_idle;progress=std::fmod(t/4,1.);hz=60;movingClip=false;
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
                clip=speed>20?black_run:black_walk;movingClip=true;
                nextPhase=std::fmod(phase+dt*(speed>20?2.27:1.39),1.);
                progress=nextPhase;
            }else if(quiet>.85)hz=15;
            int nid=frame(clip,angle,progress)+(orange?coatOffset:0);
            if(nid==id)break;
            id=nid;
        }
        if(movingClip)phase=nextPhase;
        auto& fb=atlas.get(id,s/2);
        if(!interactive && !fb.edge.empty()){
            constrainAnchor(p.x,p.y,ntx,nty,fb.edge.data(),fb.edge.size(),fb.top,radius,minTop);
            speed=std::hypot(ntx-x,nty-y)/s;
        }
        double follow=1-std::exp(-dt*(drag?28:15));
        if(changed){x=ntx;y=nty;}
        else{
            x+=(ntx-x)*follow;y+=(nty-y)*follow;
            if(speed<.3){x=ntx;y=nty;}
        }
        if(!interactive && !fb.edge.empty())
            constrainAnchor(p.x,p.y,x,y,fb.edge.data(),fb.edge.size(),fb.top,radius,minTop);
        cat.show(atlas,id,s/2,x,y);
        if(drag || t-released<.9){
            if(drag){
                vx=std::clamp(.65*vx+.35*dx/dt,-1100*s,1100*s);
                vy=std::clamp(.65*vy+.35*dy/dt,-1100*s,1100*s);
                // Mirror the ball sprite when the ball sits to the pointer's
                // left so its loose tail trails away from the pointer instead
                // of curling into the clearance circle. The dead band is kept
                // to ~4.6 degrees: measured against the baked frames, the
                // wrong mirror still keeps >= 12 px at sin <= 0.1 but dips to
                // 11.1 px by sin 0.17.
                if(std::sin(angle)>.08)flipped=true;
                else if(std::sin(angle)<-.08)flipped=false;
                // Sprite anchor is the bottom-centre of the 20.4-unit disc;
                // its centre sits 15.75 units above the anchor.
                ballX=bcx;ballY=bcy+15.75*s;
            }else{
                vx*=std::exp(-5*dt);vy*=std::exp(-5*dt);
                ballX+=vx*dt;ballY+=vy*dt;
            }
            spin=std::fmod(spin+std::hypot(vx,vy)*dt/(tau*17*s),1.);
            int alpha=drag?255:int(255*std::min(1.,(.9-t+released)*2));
            yarn.show(atlas,frame(flipped?ballFlip:ball,0,spin),s/2,ballX,ballY,alpha);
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
            file<<(pet.orange?"orange":"black")<<"\n"<<pet.size<<"\n"<<(pet.shapes?1:0)<<"\n";
        }else{
            std::ifstream file(prefs.c_str());
            std::string coat;int s,sh=1;
            if(file>>coat>>s){
                pet.orange=coat=="orange";
                if(s==55||s==78||s==116)pet.size=s;
                if(file>>sh)pet.shapes=sh!=0;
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
        add(5,L"指针形状随场景变化",pet.shapes);
        AppendMenu(m,MF_SEPARATOR,0,nullptr);
        add(3,paused?L"恢复猫猫光标":L"暂停并恢复系统指针");add(4,L"退出");
        POINT p{};GetCursorPos(&p);SetForegroundWindow(control);
        int id=TrackPopupMenu(m,TPM_RETURNCMD|TPM_RIGHTBUTTON,p.x,p.y,0,control,nullptr);
        DestroyMenu(m);PostMessage(control,WM_NULL,0,0);
        if(id==3)pause();
        if(id==4)quit=true;
        if(id==1||id==2)pet.orange=id==2;
        if(id==55||id==78||id==116)pet.size=id;
        if(id==5){pet.shapes=!pet.shapes;laser.setAdaptive(pet.shapes);}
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
        laser.setAdaptive(pet.shapes);
        RAWINPUTDEVICE mouse{1,2,RIDEV_INPUTSINK,control};
        check(RegisterRawInputDevices(&mouse,1,sizeof(mouse))!=FALSE);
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
                    if(!benchmark)laser.set(1);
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
