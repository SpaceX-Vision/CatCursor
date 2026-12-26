'use strict';
const canvas = document.querySelector('canvas');
const ctx = canvas.getContext('2d');
const ratio = devicePixelRatio;
canvas.width = canvas.height = 300 * ratio;
ctx.scale(ratio, ratio);
let cat, last, lastMove, frame, reported;
let frameCount = 0, started = 0, worst = 0;
// The macOS low-power toggle caps drawing even if the display schedules
// requestAnimationFrame at its native refresh rate.
let limited = false, nextDraw = 0;
function setLowPower(enabled) {
    limited = enabled;
    nextDraw = frameCount = started = worst = 0;
}
function tick(now) {
    if (limited) {
        if (now + 2 < nextDraw) {
            frame = requestAnimationFrame(tick);
            return;
        }
        const interval = 1000 / 60;
        if (!nextDraw || now - nextDraw > interval) nextDraw = now;
        nextDraw += interval;
    }
    if (!started) started = now;
    if (now > started + 500) {
        frameCount++;
        worst = Math.max(worst,now-last);
        if (now > started+3500) {
            webkit.messageHandlers.status.postMessage("fps "+(1000*frameCount/(now-started-500)).toFixed(1)+" worstMs "+worst.toFixed(1));
            started = frameCount = worst = 0;
        }
    }
    const dt = Math.min(.05, Math.max(.001, (now-last)/1000));
    last = now;
    const p = cat.update(dt, now);
    // Keep the original world coordinates for the rig, but repaint only the cat.
    const x = Math.round(p.x)-150, y = Math.round(p.y)-190;
    canvas.style.transform = 'translate3d('+x+'px,'+y+'px,0)';
    ctx.clearRect(0,0,300,300);
    ctx.save();
    ctx.translate(-x,-y);
    CatRig.draw(ctx,p.pose,{x:p.x,y:p.y,scale:p.scale,view:[0,0,innerWidth,innerHeight]});
    ctx.restore();
    drawYarn(p,dt,now);
    if (!reported) {
        reported = true;
        webkit.messageHandlers.status.postMessage('drawn');
    }
    frame = requestAnimationFrame(tick);
}
function input(x,y,coat,scale,action,dx,dy) {
    const now = performance.now();
    // The rig and the species-specific animation clips have separate selectors.
    CatRig.coat = coat;
    CatClips.animal = CatRig.animal;
    scale *= CatRig.ANIMALS[CatRig.animal].scale;
    if (!cat) {
        cat = CatController.create({x,y,scale});
        cat.setBounds(innerWidth,innerHeight);
        last = now-16;
        frame = requestAnimationFrame(tick);
    }
    cat.setScale(scale);
    if (!lastMove || x!==lastMove.x || y!==lastMove.y) {
        cat.pointerMove(x,y,now);
        lastMove = {x,y};
    }
    if (action==='drag' && !held) beginYarn(x,y,scale);
    if (action==='drop' && held) releaseYarn(now);
    if (action==='drag' || action==='drop') return;
    if (action==='scroll') cat.scroll(dx,dy,now);
    else if (action) cat.press(action,x,y,now);
}
function stopCat() {
    nextDraw = frameCount = started = worst = 0;
    cancelAnimationFrame(frame);
    held = false;
    yarn = cat = lastMove = null;
    ballCanvas.hidden = true;
    ctx.clearRect(0,0,300,300);
}
window.onerror = message => webkit.messageHandlers.status.postMessage(String(message));
webkit.messageHandlers.status.postMessage('ready');

// Separate layer lets the released ball travel independently of the cat.
const ballCanvas = canvas.cloneNode();
document.body.append(ballCanvas);
const brush = ballCanvas.getContext('2d');
brush.scale(ratio,ratio);
const sin = Math.sin(CatRig.ELEVATION), cos = Math.cos(CatRig.ELEVATION);
let yarn, held = false, released, gripTime, grabbed;
function beginYarn(x,y,scale) {
    yarn = createYarn();
    yarn.bounds(0,innerWidth,0,innerHeight,scale,true);
    const b = yarn.b;
    b.x = x;
    b.z = (y+b.r*cos)/sin;
    for (const [i,t] of b.tail.entries()) {
        t.x = x+i*b.r*.2;
        t.z = b.z+Math.sin(i*.62)*b.r*.42;
    }
    held = true;
    gripTime = 0;
    grabbed = cat.grab({height:b.r*1.45/scale,dy:b.r*cos});
}
function releaseYarn(now) {
    cat.drop();
    held = false;
    released = now;
    const b = yarn.b;
    const speed = Math.hypot(b.vx,b.vz);
    const factor = speed < 60 ? 0 : Math.min(1,1100/speed);
    b.vx *= factor;
    b.vz *= factor;
}
function drawYarn(p,dt,now) {
    if (!yarn) return;
    const b = yarn.b;
    if (held) {
        if (!grabbed) grabbed = cat.grab({height:b.r*1.45/p.scale,dy:b.r*cos});
        gripTime += dt;
        const g = p.grip?.g || 0, angle = p.pose.root.yaw;
        const x = p.hotspot.x, y = p.hotspot.y+b.r*cos;
        const tx = x+g*((p.grip?.x || 0)+Math.sin(angle)*b.r*.85-x);
        const ty = y+g*((p.grip?.y || 0)+Math.cos(angle)*b.r*.85*sin-y);
        const blend = Math.max(1-Math.exp(-dt/.035),Math.min(1,gripTime/.3));
        yarn.carry(b.x+(tx-b.x)*blend,b.z+(ty/sin-b.z)*blend,dt);
    } else if (now-released>=900) {
        ballCanvas.hidden = true;
        yarn = null;
        return;
    }
    yarn.step(dt,held);
    const x = Math.round(b.x)-150, y = Math.round(b.z*sin)-150;
    ballCanvas.hidden = false;
    ballCanvas.style.opacity = held ? 1 : Math.min(1,(900-now+released)/500);
    ballCanvas.style.transform = 'translate3d('+x+'px,'+y+'px,0)';
    brush.clearRect(0,0,300,300);
    brush.save();
    brush.translate(-x,-y);
    yarn.draw(brush);
    brush.restore();
}
