/* Calico coat for the existing cat rig. Spots follow the animated body
 * and are occluded by the same depth-aware decal renderer as tabby stripes. */
(() => {
    'use strict';
    const orange = '#DD883D', charcoal = '#282523';
    CatRig.addAnimal('calicoCat', {
        coats: { calico: {
            label: 'Calico cat', fur: '#F2E9DC', rim: '#776A60',
            eye: '#D88A34', lid: '#514239', pupil: '#1D1714',
            spin: [[250,240,220],[68,55,48]], mouth: '#9A4350'
        }},
        paint(ctx, rig, _pose, math, {hi}) {
            const {V, add, sub, dot, nrm, cross, bez, lerpV, mix, band, hp, DIM} = math;
            const samples = hi ? 30 : 18;
            const draw = (color, path, width, tolerance = 3) => {
                ctx.fillStyle = color;
                ctx.beginPath();
                band(ctx, path, width, samples, tolerance);
                ctx.fill();
            };
            // Map asymmetric, softly irregular spots onto the body surface.
            // Mesh cells are tested against other parts so a lifted paw or
            // the head can occlude a spot naturally.
            const bodyPoint = (f, angle) => {
                const center = bez(rig.pelvis,rig._.mid,rig.chest,f);
                const tangent = nrm(sub(bez(rig.pelvis,rig._.mid,rig.chest,Math.min(1,f+.035)),
                    bez(rig.pelvis,rig._.mid,rig.chest,Math.max(0,f-.035))));
                const proj = dot(rig._.back,tangent);
                const top=nrm(add(rig._.back,tangent,-proj));
                const side=cross(tangent,top);
                const n=add(V(top.x*Math.cos(angle),top.y*Math.cos(angle),top.z*Math.cos(angle)),
                    side,Math.sin(angle));
                const r0=mix(14.8,19,rig._.up),r1=mix(14.4,19,rig._.up),r2=mix(14.6,16.4,rig._.up);
                const q=Math.pow(28/Math.max(rig._.sl,8),.25);
                const radius=((1-f)**2*r0+2*f*(1-f)*r1+f*f*r2)*Math.max(.93,Math.min(1.13,q));
                return {p:add(center,n,radius),n};
            };
            const spot = (color, center, angle, length, breadth, seed) => {
                const sectors=hi?26:20,rings=hi?7:5;
                const sample=(r,i)=>{
                    const t=i/sectors*Math.PI*2;
                    const w=r*(1+.12*Math.sin(3*t+seed)+.07*Math.cos(5*t-seed));
                    return bodyPoint(Math.max(0,Math.min(1,center+length*w*Math.cos(t))),
                        angle+breadth*w*Math.sin(t));
                };
                const triangle=(a,b,c)=>{
                    const px=(a.p.x+b.p.x+c.p.x)/3,py=(a.p.y+b.p.y+c.p.y)/3,pz=(a.p.z+b.p.z+c.p.z)/3;
                    const face=(a.n.y+b.n.y+c.n.y)*math.SE+(a.n.z+b.n.z+c.n.z)*math.CE;
                    const sample=math.project(V(px,py,pz));
                    if(face<=.03 || math.depthAt(sample.x,sample.y,1<<math.BODY)>sample.depth+4) return;
                    const points=[a,b,c].map(p=>math.project(p.p));
                    ctx.moveTo(points[0].x,points[0].y);
                    ctx.lineTo(points[1].x,points[1].y);ctx.lineTo(points[2].x,points[2].y);ctx.closePath();
                };
                ctx.fillStyle=color;ctx.beginPath();
                const core=sample(0,0);
                const grid=Array.from({length:rings},(_,r)=>Array.from({length:sectors},(_,i)=>sample((r+1)/rings,i)));
                for(let i=0;i<sectors;i++) {
                    const next=(i+1)%sectors;
                    triangle(core,grid[0][i],grid[0][next]);
                    for(let r=0;r<rings-1;r++) {
                        const a=grid[r][i],b=grid[r+1][i];
                        const c=grid[r+1][next],d=grid[r][next];
                        triangle(a,b,c);triangle(a,c,d);
                    }
                }
                ctx.fill();
            };
            spot(charcoal,.25,-.38,.25,1.8,1);
            spot(orange,.70,1.0,.25,1.6,3);
            spot(charcoal,.26,2.4,.20,.75,6);
            spot(orange,.75,-1.9,.21,.85,4);
            // Head patches move with the head independently from the body.
            const axes = [nrm(rig.headAxes.x),nrm(rig.headAxes.y),nrm(rig.headAxes.z)];
            function onHead(az,el) {
                const [rx,ry,rz] = DIM.skull;
                const x=rx*Math.sin(az), y=ry*Math.cos(az)*Math.sin(el),
                    z=rz*Math.cos(az)*Math.cos(el);
                const a=x/(rx*rx), b=y/(ry*ry), c=z/(rz*rz);
                return {p:hp(rig,x,y,z),n:nrm(add(add(V(axes[0].x*a,axes[0].y*a,axes[0].z*a),
                    axes[1],b),axes[2],c))};
            }
            const head = (az0,az1,el0,el1) => k => {
                const t=(k+1)/2;
                const p = onHead(mix(az0,az1,t),mix(el0,el1,t));
                const q = onHead(mix(az0,az1,t+.025),mix(el0,el1,t+.025));
                return {...p,t:nrm(cross(sub(q.p,p.p),p.n))};
            };
            draw(orange,head(.21,1.36,1.34,-.16),10.2,2.2);
            draw(charcoal,head(-.25,-1.42,1.44,-.03),10.0,2.2);
            draw(orange,head(1.03,1.34,1.80,2.85),9,2.2);
            draw(charcoal,head(-1.08,-.40,1.63,2.66),9,2.2);
            // The ear coat continues the adjacent head patch. Its
            // projected triangle is clipped by the actual cat silhouette.
            // Skip a hidden ear so it does not paint over the face.
            for (const [ear,color,part] of [[rig.earL,orange,math.EARL],[rig.earR,charcoal,math.EARR]]) {
                const tip=math.project(ear.tip), base=math.project(ear.base);
                if (math.depthAt(tip.x,tip.y,1<<part)>tip.depth+4) continue;
                const dx=tip.x-base.x,dy=tip.y-base.y,len=Math.hypot(dx,dy)||1;
                const nx=-dy/len,ny=dx/len;
                const bx=base.x+dx*.04,by=base.y+dy*.04;
                ctx.fillStyle=color;ctx.beginPath();
                ctx.moveTo(tip.x+dx*.14+nx*2,tip.y+dy*.14+ny*2);
                ctx.lineTo(tip.x+dx*.14-nx*2,tip.y+dy*.14-ny*2);
                ctx.lineTo(bx-nx*10,by-ny*10);
                ctx.quadraticCurveTo(base.x-dx*.23,base.y-dy*.23,bx+nx*10,by+ny*10);
                ctx.closePath();ctx.fill();
            }
            // Tail has broad alternating patches with white between them.
            for (const [color,at,width] of [[charcoal,2.2,5.1],[orange,6.1,4.5],[charcoal,10.3,3.5]]) {
                const i=Math.floor(at), center=lerpV(rig.tail[i],rig.tail[i+1],at-i);
                const tangent=nrm(sub(rig.tail[i+1],rig.tail[i]));
                const view=V(0,math.SE,math.CE);
                const top=nrm(sub(view,V(tangent.x*dot(view,tangent),tangent.y*dot(view,tangent),tangent.z*dot(view,tangent))));
                const side=cross(tangent,top);
                draw(color,k=>{
                    const angle=k*2.1;
                    const n=add(V(top.x*Math.cos(angle),top.y*Math.cos(angle),top.z*Math.cos(angle)),side,Math.sin(angle));
                    return {p:add(center,n,rig._.tr(at)),n,t:tangent};
                },width,1.8);
            }
        }
    });
})();
