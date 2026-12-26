/* Calico is a white coat with asymmetric black and orange patches. The
 * pattern is evaluated on the visible 3D surface, not as flat screen decals,
 * so it follows the head, spine, ears and tail as the original cat moves. */
(() => {
    'use strict';
    const orange = '#DD883D', charcoal = '#282523';
    const pigment = [null,[221,136,61],[40,37,35]];
    let surface;
    const clamp=(x,lo,hi)=>Math.max(lo,Math.min(hi,x));
    const irregular=(x,y,z,seed)=>
        .11*Math.sin(5*x+3*y-2*z+seed)+.065*Math.sin(9*y+4*z-3*x+seed*1.9)+
        .045*Math.cos(13*z+6*x-2*y+seed);
    const lobe=(x,y,z,cx,cy,cz,rx,ry,rz,seed)=>
        1-((x-cx)/rx)**2-((y-cy)/ry)**2-((z-cz)/rz)**2+irregular(x,y,z,seed);
    function headCoat(x,y,z) {
        // One large ginger cap and one dark cap, with a crooked white blaze
        // down the forehead and a white muzzle and chin.
        if(y>1.06) {
            return x>.05+.10*Math.sin(y*3.5)?1:2;
        }
        if(y<-.42) return 0;
        const ginger=Math.max(
            lobe(x,y,z,.68,.64,.18,1.00,.89,1.46,1),
            lobe(x,y,z,.91,.15,.54,.64,.53,.78,4));
        const dark=Math.max(
            lobe(x,y,z,-.74,.69,-.10,.76,.88,1.37,6),
            lobe(x,y,z,-.89,.36,.61,.56,.60,.72,3));
        const blaze=.12+.11*Math.sin((y+.3)*2.7)+.06*Math.sin(z*5);
        if(z>.32 && Math.abs(x-blaze)<.18+.16*clamp(1-y,0,1) && y<.76) return 0;
        return ginger>0 && ginger>dark?1:dark>0?2:0;
    }
    function bodyCoat(x,y,z) {
        // Broad saddle/hip spots and smaller secondary flecks. Keep the
        // belly and paws white. x = flank, y = height, z = along the spine.
        if(y<-.22)return 0;
        const ginger=Math.max(
            lobe(x,y,z,.75,.55,.46,1.22,1.02,.83,2),
            lobe(x,y,z,-.65,.33,-.75,.56,.66,.56,7),
            lobe(x,y,z,.40,.91,-.91,.73,.68,.49,5));
        const dark=Math.max(
            lobe(x,y,z,-.68,.70,-.10,1.10,1.16,.94,3),
            lobe(x,y,z,.85,.51,-.69,.65,.78,.58,4),
            lobe(x,y,z,-.78,.36,.89,.65,.67,.51,6));
        return ginger>0 && ginger>dark?1:dark>0?2:0;
    }
    CatRig.addAnimal('calicoCat', {
        coats: {calico:{
            label:'Calico cat',fur:'#F2E9DC',rim:'#776A60',eye:'#D88A34',
            lid:'#514239',pupil:'#1D1714',spin:[[250,240,220],[68,55,48]],mouth:'#9A4350'
        }},
        paint(ctx,rig,_pose,math,{hi}){
            const {V,dot,sub,nrm,project,depthAt}=math;
            const headAxes=rig.headAxes,head=rig.head;
            const hx=headAxes.x,hy=headAxes.y,hz=headAxes.z;
            const invX=1/dot(hx,hx),invY=1/dot(hy,hy),invZ=1/dot(hz,hz);
            const [rx,ry,rz]=math.DIM.skull;
            const rootF=rig._.F;
            const right=nrm(rootF.dir(V(1,0,0))),up=nrm(rootF.dir(V(0,1,0))),
                  forward=nrm(sub(rig.chest,rig.pelvis));
            const center=V((rig.chest.x+rig.pelvis.x)/2,(rig.chest.y+rig.pelvis.y)/2,(rig.chest.z+rig.pelvis.z)/2);
            const tail=rig.tail.map((p,i)=>i<rig.tail.length-1?{
                p,d:sub(rig.tail[i+1],p),r:rig._.tr(i)
            }:null).filter(Boolean);
            for(const s of tail)s.inv=1/Math.max(.001,dot(s.d,s.d));
            function color(p) {
                const h=sub(p,head),x=dot(h,hx)*invX/rx,y=dot(h,hy)*invY/ry,z=dot(h,hz)*invZ/rz;
                // The same projection is also applied to each ear, so a
                // tilted ear has a continuous patch rather than a triangle.
                if(x*x+y*y+z*z<1.15 || (y>.72 && y<2.65 && Math.abs(x)<1.35 && Math.abs(z)<1.05))
                    return headCoat(x,y,z);
                for(let i=tail.length-1;i>=1;i--){
                    const s=tail[i],v=sub(p,s.p),t=clamp(dot(v,s.d)*s.inv,0,1);
                    const vx=v.x-s.d.x*t,vy=v.y-s.d.y*t,vz=v.z-s.d.z*t;
                    if(vx*vx+vy*vy+vz*vz>(s.r+.8)**2) continue;
                    const along=(i+t)/(tail.length);
                    if(along>.85)return 2;
                    return Math.sin(along*17+1.2+vx*.28+vy*.15+vz*.23)>-.18?2:1;
                }
                const b=sub(p,center),bx=dot(b,right)/16,by=dot(b,up)/15,bz=dot(b,forward)/24;
                if(Math.abs(bx)>1.35 || Math.abs(bz)>1.35)return 0;
                return bodyCoat(bx,by,bz);
            }
            // Work only within the rig's current bounds. Coarse sampling in
            // ordinary cursor mode keeps work proportional to its tiny size.
            const centers=[rig.pelvis,rig.chest,rig.head,rig.earL.tip,rig.earR.tip,...rig.tail,
                rig.legFL.paw,rig.legFR.paw,rig.legBL.paw,rig.legBR.paw];
            let x0=Infinity,y0=Infinity,x1=-Infinity,y1=-Infinity;
            for(const p of centers){const v=project(p);x0=Math.min(x0,v.x);x1=Math.max(x1,v.x);y0=Math.min(y0,v.y);y1=Math.max(y1,v.y);}
            x0-=22;y0-=20;x1+=22;y1+=20;
            const step=hi?.65:1.05;
            const width=Math.ceil((x1-x0)/step),height=Math.ceil((y1-y0)/step);
            if(!surface)surface=typeof document!=="undefined"
                ? document.createElement("canvas")
                : globalThis.CatCalicoCanvas(1,1);
            if(surface.width!==width)surface.width=width;
            if(surface.height!==height)surface.height=height;
            const paint=surface.getContext("2d"), pixels=paint.createImageData(width,height);
            const validity=new Uint8Array(width*height);
            for(let j=0;j<height;j++){
                const sy=y0+(j+.5)*step;
                for(let i=0;i<width;i++){
                    const sx=x0+(i+.5)*step,depth=depthAt(sx,sy,0);
                    if(depth<=-1e8)continue;
                    validity[j*width+i]=1;
                    const tone=color(V(sx,depth*math.SE-sy*math.CE,sy*math.SE+depth*math.CE));
                    if(!tone)continue;
                    const idx=(j*width+i)*4,rgb=pigment[tone];
                    pixels.data[idx]=rgb[0];pixels.data[idx+1]=rgb[1];pixels.data[idx+2]=rgb[2];
                    pixels.data[idx+3]=255;
                }
            }
            // The rig's outline can bridge small gaps between its surface
            // primitives. Extend the nearby color through those uncovered
            // samples only; preserve deliberately white visible surface.
            for(let j=1;j<height-1;j++)for(let i=1;i<width-1;i++){
                const at=j*width+i;
                if(validity[at])continue;
                let best=-1;
                for(const d of [-1,1,-width,width,-width-1,-width+1,width-1,width+1]){
                    if(validity[at+d]&&pixels.data[(at+d)*4+3]===255){best=at+d;break;}
                }
                if(best>=0)for(let k=0;k<4;k++)pixels.data[at*4+k]=pixels.data[best*4+k];
            }
            paint.putImageData(pixels,0,0);
            ctx.save();
            ctx.imageSmoothingEnabled=true;
            ctx.imageSmoothingQuality="medium";
            ctx.drawImage(surface,x0,y0,width*step,height*step);
            ctx.restore();
        }
    });
})();
