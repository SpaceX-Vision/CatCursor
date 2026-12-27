'use strict';
// The only build-time dependency is the same pinned canvas package as upstream.
// Workers prepare independent directions. Assembly order is deterministic.
const fs = require('node:fs');
const path = require('node:path');
const { Worker, isMainThread, parentPort } = require('node:worker_threads');
const tau = Math.PI * 2, scale = 1.5;
const plan = [
    ['walk',40,72], ['run',40,48], ['idle',40,8], ['stretch',40,48],
    ['pawLeft',16,28], ['pawRight',16,28], ['pawBoth',16,32],
    ['sitDown',1,24], ['sit',1,40], ['lieDown',1,88], ['sleep',1,36],
    ['wake',1,28], ['roll',1,54], ['spinFall',1,132], ['purr360',1,56]
];

if (isMainThread) {
    const out = process.argv[2];
    fs.mkdirSync(out,{recursive:true});
    const jobs = [], frames = [], header = ['constexpr double bakeScale = '+scale+';'];
    let first = 0, done = 0;
    function clip(coat, key, dirs, count) {
        const name = coat ? coat+'_'+key : key;
        header.push('constexpr Clip '+name+'{'+[first,dirs,count].join(',')+'};');
        for(let d = 0; d < dirs; d++) {
            jobs.push({key,coat,count,first,angle:dirs===1 ? -Math.PI/4 : tau*d/dirs});
            first += count;
        }
    }
    for(const coat of ['black','orange']) {
        if (coat === 'orange') header.push('constexpr int coatOffset = '+first+';');
        for(const row of plan) clip(coat,...row);
    }
    clip('', 'ball', 1, 80);
    function finish(){
        const table = Buffer.alloc(first * 24);
        let offset = table.length;
        const chunks = [table];
        for (let i=0; i<first; i++) {
            const {x,y,w,h,png} = frames[i];
            [x,y,w,h,offset,png.length].forEach((v,j)=>table.writeInt32LE(v,i*24+j*4));
            chunks.push(png);
            offset += png.length;
        }
        fs.writeFileSync(path.join(out,'frames.bin'),Buffer.concat(chunks,offset));
        fs.writeFileSync(path.join(out,'clips.h'),header.join('\n')+'\n');
        console.log(first, 'frames,', offset, 'bytes');
    }
    // Check resting poses first so any clipping error surfaces immediately.
    jobs.sort((a,b)=>Number(b.coat && b.angle===-Math.PI/4)-Number(a.coat && a.angle===-Math.PI/4));
    const total=jobs.length;
    for(let i=0;i<4;i++){
        const worker = new Worker(__filename);
        function next(){
            const job=jobs.shift();
            if(job)worker.postMessage(job);
            else worker.postMessage(null);
        }
        worker.on('message', ({start,group})=>{
            for(let j=0;j<group.length;j++)frames[start+j]=group[j];
            if(++done%80===0) console.log('Baked',done,'of',total,'directions');
            next();
            if(done===total)finish();
        });
        worker.on('error',error=>{console.error(error);process.exit(1);});
        next();
    }
} else {
    const {createCanvas} = require('@napi-rs/canvas');
    const {poseAt} = require('./poses.cjs');
    const side=480, origin=side/2;
    const canvas=createCanvas(side,side),ctx=canvas.getContext('2d');
    const tile=createCanvas(1,1);
    const anchored = new Set(['idle','sitDown','sit','lieDown','sleep','wake']);
    function yarnDraw(count) {
        const yarn = Function(fs.readFileSync('../../Resources/yarn.js','utf8')+';return createYarn()')();
        yarn.bounds(-500,1000,-500,500,1,true);
        const b = yarn.b;
        b.x=b.z=0;
        return f=>{
            yarn.carry(b.x+tau*b.r/count,0,1/60);
            b.x=0;
            b.tail.forEach((p,i)=>{p.x=i*3.4;p.z=7*Math.sin(i*.62+tau*f/count)});
            yarn.draw(ctx);
        };
    }
    function bake({key,coat,count,angle}) {
        const yarn=key==='ball' ? yarnDraw(count) : null;
        const samples=[];
        let left=side,top=side,right=0,bottom=0;
        const loop=CatClips.clips[key]?.loop;
        for(let f=0; f<count; f++) {
            ctx.resetTransform();
            ctx.clearRect(0,0,side,side);
            ctx.save();
            ctx.translate(origin,origin);
            ctx.scale(scale,scale);
            if (yarn) yarn(f);
            else {
                const pose=poseAt(key, f/(loop?count:count-1), angle);
                pose.root.yaw+=angle;
                CatRig.draw(ctx,pose,{coat});
            }
            ctx.restore();
            const pixels=canvas.data();
            let x0=side,y0=side,x1=-1,y1=-1;
            for(let i=3;i<pixels.length;i+=4) {
                if(!pixels[i])continue;
                const x=(i>>2)%side, y=Math.floor(i/(4*side));
                x0=Math.min(x,x0);x1=Math.max(x,x1);
                y0=Math.min(y,y0);y1=Math.max(y,y1);
            }
            if(x0<=0||y0<=0||x1>=side-1||y1>=side-1||x0>x1) throw Error('Invalid '+key+' frame '+f);
            left=Math.min(left,x0);right=Math.max(right,x1+1);
            top=Math.min(top,y0);bottom=Math.max(bottom,y1+1);
            samples.push({data:ctx.getImageData(x0,y0,x1-x0+1,y1-y0+1),x0,y0});
        }
        // A single crop for the entire stride avoids fractional rounding shimmer.
        // Use an identical origin for ALL resting clips including the moving Zs.
        if (anchored.has(key)) {
            if (left<48 || right>432 || top<8 || bottom>364)
                throw Error('Rest bounds for '+key+': '+[left,top,right,bottom]);
            left=48;right=432;top=8;bottom=364;
        } else {
            left=Math.floor(left/6)*6;top=Math.floor(top/6)*6;
            right=Math.ceil(right/6)*6;bottom=Math.ceil(bottom/6)*6;
        }
        const w=right-left,h=bottom-top;
        tile.width=w;tile.height=h;
        const g=tile.getContext('2d');
        return samples.map(({data,x0,y0})=>{
            g.clearRect(0,0,w,h);
            g.putImageData(data,x0-left,y0-top);
            return {x:left-origin,y:top-origin,w,h,png:Uint8Array.from(tile.toBuffer('image/png'))};
        });
    }
    parentPort.on('message', job=>{
        if(!job) { parentPort.close(); return; }
        const group=bake(job);
        parentPort.postMessage({start:job.first,group},group.map(item=>item.png.buffer));
    });
}
