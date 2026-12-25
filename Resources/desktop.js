'use strict';
const canvas = document.querySelector('canvas');
const ctx = canvas.getContext('2d');
const ratio = devicePixelRatio;
canvas.width = canvas.height = 300 * ratio;
ctx.scale(ratio, ratio);
let cat, last, lastMove, frame, reported, sleepAfter = 1;
let grooming, groomTransition = null, groomSettleUntil = 0, groomSitStart = null, groomPlan = [];
let lastGroomName = null, lastGroomStreak = 0, previousCatState = null;
let frameCount = 0, started = 0, worst = 0;
const openLayer = document.createElement('canvas');
const closedLayer = document.createElement('canvas');
const compositeLayer = document.createElement('canvas');
for (const layer of [openLayer, closedLayer, compositeLayer]) {
    layer.width = canvas.width;
    layer.height = canvas.height;
}
const openCtx = openLayer.getContext('2d', {willReadFrequently: true});
const closedCtx = closedLayer.getContext('2d', {willReadFrequently: true});
const compositeCtx = compositeLayer.getContext('2d', {willReadFrequently: true});
openCtx.setTransform(ratio, 0, 0, ratio, 0, 0);
closedCtx.setTransform(ratio, 0, 0, ratio, 0, 0);
function tick(now) {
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
    updateIdleGroom(now, p.state);
    let pose = p.pose, eyeAmount = 0;
    if (grooming) {
        const elapsed = (now-grooming.started)/1000;
        if (grooming.name === 'lickPaw') {
            pose = FirstBasedSeatedPreview.poseAt(elapsed);
        } else {
            pose = EarScratchPreview.poseAt(elapsed);
            eyeAmount = EarScratchPreview.eyelidAt(elapsed).amount;
        }
    } else if (groomTransition) {
        const progress = Math.min(1, Math.max(0, (now-groomTransition.started)/400));
        const blend = progress*progress*(3-2*progress);
        pose = CatPose.lerp(groomTransition.from, p.pose, blend);
    }
    // Keep the original world coordinates for the rig, but repaint only the cat.
    const x = Math.round(p.x)-150, y = Math.round(p.y)-190;
    canvas.style.transform = 'translate3d('+x+'px,'+y+'px,0)';
    if (eyeAmount > .01) {
        drawClosedEyeComposite(pose, p, x, y, eyeAmount);
    } else {
        ctx.clearRect(0,0,300,300);
        ctx.save();
        ctx.translate(-x,-y);
        CatRig.draw(ctx,pose,{x:p.x,y:p.y,scale:p.scale,view:[0,0,innerWidth,innerHeight]});
        ctx.restore();
    }
    drawYarn(p,dt,now);
    if (!reported) {
        reported = true;
        webkit.messageHandlers.status.postMessage('drawn');
    }
    frame = requestAnimationFrame(tick);
}

function groomDuration(name) {
    return name === 'lickPaw' ? FirstBasedSeatedPreview.duration : EarScratchPreview.duration;
}

function syncSleepTune() {
    if (!cat) return;
    cat._.TUNE.sitAfter = 2;
    const suspended = !!grooming || groomSettleUntil > performance.now();
    cat._.TUNE.sleepAfter = suspended ? Number.MAX_SAFE_INTEGER : 2 + sleepAfter;
}

function buildGroomPlan() {
    groomPlan = [];
    if (sleepAfter < 5) return;
    const reserve = 3.9;
    if (sleepAfter < 10) {
        groomPlan.push(Math.random() * Math.max(0, sleepAfter-reserve));
        return;
    }
    for (let block=0; block+10 <= sleepAfter; block += 10) {
        const latest = Math.min(block+10, sleepAfter)-reserve;
        if (latest >= block) groomPlan.push(block + Math.random()*(latest-block));
    }
    groomPlan.sort((a,b) => a-b);
}

function nextGroomName() {
    let name;
    if (lastGroomName && lastGroomStreak >= 2) {
        name = lastGroomName === 'lickPaw' ? 'earScratch' : 'lickPaw';
    } else {
        name = Math.random() < .5 ? 'lickPaw' : 'earScratch';
    }
    if (name === lastGroomName) lastGroomStreak++;
    else {
        lastGroomName = name;
        lastGroomStreak = 1;
    }
    return name;
}

function updateIdleGroom(now, state) {
    if (grooming) {
        if ((now-grooming.started)/1000 >= groomDuration(grooming.name)) {
            const name = grooming.name;
            const finalPose = name === 'lickPaw'
                ? FirstBasedSeatedPreview.poseAt(FirstBasedSeatedPreview.duration)
                : EarScratchPreview.poseAt(EarScratchPreview.duration);
            grooming = null;
            groomTransition = {started: now, from: finalPose};
            groomSettleUntil = now+750;
            syncSleepTune();
        }
        previousCatState = state;
        return;
    }
    if (groomTransition && now-groomTransition.started >= 400) groomTransition = null;
    if (groomSettleUntil) {
        if (now < groomSettleUntil) {
            previousCatState = state;
            return;
        }
        groomSettleUntil = 0;
        syncSleepTune();
    }
    if (state !== 'sit') {
        if (previousCatState === 'sit') {
            groomSitStart = null;
            groomPlan = [];
        }
        previousCatState = state;
        return;
    }
    if (groomSitStart == null) {
        groomSitStart = now;
        buildGroomPlan();
    }
    const elapsed = (now-groomSitStart)/1000;
    if (groomPlan.length && elapsed >= groomPlan[0]) {
        groomPlan.shift();
        grooming = {name: nextGroomName(), started: now};
        syncSleepTune();
    }
    previousCatState = state;
}

function cancelIdleGroom() {
    grooming = null;
    groomTransition = null;
    groomSettleUntil = 0;
    groomSitStart = null;
    groomPlan = [];
    previousCatState = null;
    syncSleepTune();
}

function drawCatPose(target, pose, p, x, y) {
    target.clearRect(0,0,300,300);
    target.save();
    target.translate(-x,-y);
    CatRig.draw(target,pose,{x:p.x,y:p.y,scale:p.scale,view:[0,0,innerWidth,innerHeight]});
    target.restore();
}

function drawClosedEyeComposite(pose, p, x, y, amount) {
    drawCatPose(openCtx, pose, p, x, y);
    const closedPose = CatClips.tools.clone(pose);
    closedPose.eyes.open = 1-amount;
    drawCatPose(closedCtx, closedPose, p, x, y);

    compositeCtx.save();
    compositeCtx.setTransform(1,0,0,1,0,0);
    compositeCtx.clearRect(0,0,compositeLayer.width,compositeLayer.height);
    compositeCtx.drawImage(openLayer,0,0);
    compositeCtx.restore();

    const eyeX = 150 + 6.7*p.scale;
    const eyeY = 190 - 32*p.scale;
    const padX = 14*p.scale+2, padY = 12*p.scale+2;
    // Keep the replacement strictly on the paw side of the face. The naive
    // rectangle used to overlap the left eye at smaller cat sizes.
    const divider = 150 + .75*p.scale;
    const leftEdge = Math.max(eyeX-padX, divider);
    const left = Math.max(0,Math.floor(leftEdge*ratio));
    const top = Math.max(0,Math.floor((eyeY-padY)*ratio));
    const width = Math.min(compositeLayer.width-left,Math.ceil((eyeX+padX-leftEdge)*ratio));
    const height = Math.min(compositeLayer.height-top,Math.ceil(padY*2*ratio));
    const open = compositeCtx.getImageData(left,top,width,height);
    const closed = closedCtx.getImageData(left,top,width,height);
    for (let i=0; i<open.data.length; i+=4) {
        const changed = Math.max(
            Math.abs(open.data[i]-closed.data[i]),
            Math.abs(open.data[i+1]-closed.data[i+1]),
            Math.abs(open.data[i+2]-closed.data[i+2]),
            Math.abs(open.data[i+3]-closed.data[i+3])
        );
        if (changed > 1) {
            open.data[i] = closed.data[i];
            open.data[i+1] = closed.data[i+1];
            open.data[i+2] = closed.data[i+2];
            open.data[i+3] = closed.data[i+3];
        }
    }
    compositeCtx.putImageData(open,left,top);
    ctx.save();
    ctx.setTransform(1,0,0,1,0,0);
    ctx.clearRect(0,0,canvas.width,canvas.height);
    ctx.drawImage(compositeLayer,0,0);
    ctx.restore();
}

function setSleepAfter(seconds) {
    const value = Number(seconds);
    if (!Number.isFinite(value) || value < 1 || value > 60) return;
    sleepAfter = value;
    if (cat && cat.state === 'sit' && !grooming && !groomSettleUntil) {
        groomSitStart = performance.now();
        buildGroomPlan();
    }
    syncSleepTune();
}
function input(x,y,coat,scale,action,dx,dy) {
    const now = performance.now();
    const pointerMoved = !lastMove || x!==lastMove.x || y!==lastMove.y;
    if (pointerMoved || (action && action !== 'appear')) cancelIdleGroom();
    CatRig.coat = coat;
    if (!cat) {
        const entering = action === 'appear';
        const edge = 78 * scale;
        // Start just outside the nearest corner. Pointer search sees the long
        // jump and uses the controller's fastest dash, making the cat pounce in.
        const startX = x < innerWidth / 2 ? -edge : innerWidth + edge;
        const startY = y < innerHeight / 2 ? -edge : innerHeight + edge;
        cat = CatController.create({x: entering ? startX : x, y: entering ? startY : y, scale});
        cat.setBounds(innerWidth,innerHeight);
        last = now-16;
        frame = requestAnimationFrame(tick);
    }
    if (action === 'appear') action = '';
    syncSleepTune();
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
    cancelAnimationFrame(frame);
    held = false;
    yarn = cat = lastMove = null;
    grooming = null;
    groomTransition = null;
    groomSettleUntil = 0;
    groomSitStart = null;
    groomPlan = [];
    previousCatState = null;
    lastGroomName = null;
    lastGroomStreak = 0;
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
