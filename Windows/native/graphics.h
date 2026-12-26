#pragma once
#include <wincodec.h>
#include <wrl/client.h>
#include <array>
#include <algorithm>
#include <cmath>
#include <stdexcept>
using Microsoft::WRL::ComPtr;
struct Clip {int first, dirs, count;};
#include "clips.h"
struct Frame {int x,y,w,h,offset,length;};
static_assert(sizeof(Frame)==24);
inline void check(bool ok) { if(!ok) throw std::runtime_error("Windows operation failed"); }
inline void hr(HRESULT result) { check(SUCCEEDED(result)); }

struct Bitmap {
    int id=-1, width=0,height=0,x=0,y=0;
    double scale=0;
    HBITMAP image=nullptr;
    size_t bytes() const {return size_t(width)*height*4;}
    void reset(){
        if(image) DeleteObject(image);
        image=nullptr;
        id=-1;
    }
    ~Bitmap() {reset();}
};

// All frames are embedded compressed. Only a bounded set of scaled, premultiplied
// DIBs is resident in the cache. No full-screen surface or graphics device.
class Atlas {
    ComPtr<IWICImagingFactory> factory;
    const BYTE* bytes=nullptr;
    // Bound both GDI handles and decoded pixels on high-DPI displays.
    static constexpr size_t budget=4*1024*1024;
    std::array<Bitmap,40> cache;
    size_t head=0,count=0,used=0;
public:
    // UpdateLayeredWindow keeps its own copy. A stationary layer needs no DIBs.
    void clear(){
        for(auto& b:cache)b.reset();
        head=count=used=0;
    }
    void init(){
        hr(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(&factory)));
        auto res=FindResource(nullptr,MAKEINTRESOURCE(102),RT_RCDATA);
        check(res!=nullptr);
        bytes=static_cast<const BYTE*>(LockResource(LoadResource(nullptr,res)));
        check(bytes!=nullptr);
    }
    Bitmap& get(int id,double scale){
        for(auto& b:cache) if(b.id==id && b.scale==scale) return b;
        const Frame& f=reinterpret_cast<const Frame*>(bytes)[id];
        int width=std::max(1,int(std::round(f.w*scale)));
        int height=std::max(1,int(std::round(f.h*scale)));
        size_t needed=size_t(width)*height*4;
        while(count && (count==cache.size() || used+needed>budget)){
            auto& old=cache[head];
            used-=old.bytes();
            old.reset();
            head=(head+1)%cache.size();
            --count;
        }
        auto& b=cache[(head+count)%cache.size()];
        ComPtr<IWICStream> stream;
        hr(factory->CreateStream(&stream));
        hr(stream->InitializeFromMemory(const_cast<BYTE*>(bytes+f.offset),f.length));
        ComPtr<IWICBitmapDecoder> decoder;
        hr(factory->CreateDecoderFromStream(stream.Get(),nullptr,WICDecodeMetadataCacheOnDemand,&decoder));
        ComPtr<IWICBitmapFrameDecode> png;
        hr(decoder->GetFrame(0,&png));
        ComPtr<IWICFormatConverter> rgba;
        hr(factory->CreateFormatConverter(&rgba));
        hr(rgba->Initialize(png.Get(),GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom));
        b.width=width;
        b.height=height;
        b.x=int(std::round(f.x*scale)); b.y=int(std::round(f.y*scale));
        ComPtr<IWICBitmapScaler> scaled;
        hr(factory->CreateBitmapScaler(&scaled));
        hr(scaled->Initialize(rgba.Get(),b.width,b.height,WICBitmapInterpolationModeLinear));
        BITMAPINFO info{};
        info.bmiHeader={sizeof(BITMAPINFOHEADER),b.width,-b.height,1,32,BI_RGB};
        void* pixels=nullptr;
        b.image=CreateDIBSection(nullptr,&info,DIB_RGB_COLORS,&pixels,nullptr,0);
        check(b.image!=nullptr);
        hr(scaled->CopyPixels(nullptr,4*b.width,4*b.width*b.height,static_cast<BYTE*>(pixels)));
        b.id=id;b.scale=scale;
        used+=b.bytes();
        ++count;
        return b;
    }
};
struct Layer {
    HWND hwnd=nullptr;
    HDC dc=CreateCompatibleDC(nullptr);
    int last=-1,opacity=0;
    double zoom=0;
    POINT pos{};
    ~Layer(){DeleteDC(dc);}
    void hide(){if(last!=-1)ShowWindow(hwnd,SW_HIDE);last=-1;}
    void show(Atlas& atlas,int id,double scale,double x,double y,int alpha=255){
        auto& b=atlas.get(id,scale);
        POINT p{LONG(std::round(x))+b.x,LONG(std::round(y))+b.y};
        if(last==id && zoom==scale && alpha==opacity){
            if(p.x!=pos.x||p.y!=pos.y)
                SetWindowPos(hwnd,nullptr,p.x,p.y,0,0,SWP_NOSIZE|SWP_NOZORDER|SWP_NOACTIVATE);
        }else{
            auto old=SelectObject(dc,b.image);
            SIZE sz{b.width,b.height}; POINT src{};
            BLENDFUNCTION blend{AC_SRC_OVER,0,BYTE(alpha),AC_SRC_ALPHA};
            auto ok=UpdateLayeredWindow(hwnd,nullptr,&p,&sz,dc,&src,0,&blend,ULW_ALPHA);
            SelectObject(dc,old);
            check(ok!=FALSE);
            if(last==-1) ShowWindow(hwnd,SW_SHOWNOACTIVATE);
        }
        pos=p;last=id;zoom=scale;opacity=alpha;
    }
};
