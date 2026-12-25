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
let visualX = 0, visualY = 0, visualReady = false;
let visualVelocityX = 0, visualVelocityY = 0;
let speechless = null, catchupFailedSince = null;
const cursorSamples = [];
const visualCatchupMax = 2200;
const visualCatchupEase = .03;
const catchupLagLimit = 260;
const catchupSpeedLimit = 1400;
const catchupFailureMs = 2000;
const pointerStopSpeed = 80;
const pointerStopMs = 250;
const speechlessBlendMs = 400;
const actionStates = new Set(['purr360','spinFall','roll','meow','stretch','loading','pawLeft','pawRight','pawBoth']);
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
    updateSpeechlessState(now, p);
    if (speechless && !speechless.exiting) {
        decelerateVisualPosition(speechless, dt);
    } else {
        updateVisualPosition(p, dt);
    }
    if (!speechless) updateIdleGroom(now, p.state);
    let pose = p.pose, eyeAmount = 0, deadpanAmount = 0, speechDots = null;
    if (speechless) {
        const render = speechlessRenderState(now, p);
        pose = render.pose;
        deadpanAmount = render.eyes;
        speechDots = render.dots;
    } else if (grooming) {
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
    const x = p.x-150, y = p.y-190;
    canvas.style.transform = 'translate3d('+(visualX-150)+'px,'+(visualY-190)+'px,0)';
    if (eyeAmount > .01) {
        drawClosedEyeComposite(pose, p, x, y, eyeAmount);
    } else {
        ctx.clearRect(0,0,300,300);
        ctx.save();
        ctx.translate(-x,-y);
        CatRig.draw(ctx,pose,{x:p.x,y:p.y,scale:p.scale,view:[0,0,innerWidth,innerHeight]});
        if (deadpanAmount > .01) drawSpeechlessEyes(ctx, pose, p.scale, deadpanAmount);
        ctx.restore();
    }
    if (speechDots) drawSpeechDots(pose, p.scale, speechDots, now);
    drawYarn(p,dt,now);
    if (!reported) {
        reported = true;
        webkit.messageHandlers.status.postMessage('drawn');
    }
    frame = requestAnimationFrame(tick);
}

function updateVisualPosition(p, dt) {
    if (!visualReady) {
        visualX = p.x;
        visualY = p.y;
        visualVelocityX = visualVelocityY = 0;
        visualReady = true;
        return;
    }
    if (held) {
        visualX = p.x;
        visualY = p.y;
        visualVelocityX = visualVelocityY = 0;
        return;
    }
    const dx = p.x-visualX, dy = p.y-visualY;
    const distance = Math.hypot(dx, dy);
    if (distance < .02) {
        visualX = p.x;
        visualY = p.y;
        visualVelocityX = visualVelocityY = 0;
        return;
    }
    const beforeX = visualX, beforeY = visualY;
    const visualDt = Math.min(dt, .016);
    const ease = 1-Math.exp(-visualDt/visualCatchupEase);
    const fraction = Math.min(ease, visualCatchupMax*visualDt/distance);
    visualX += dx*fraction;
    visualY += dy*fraction;
    visualVelocityX = (visualX-beforeX)/dt;
    visualVelocityY = (visualY-beforeY)/dt;
}

function decelerateVisualPosition(state, dt) {
    const visualDt = Math.min(dt, .016);
    visualX += state.vx*visualDt;
    visualY += state.vy*visualDt;
    const decay = Math.exp(-visualDt/.11);
    state.vx *= decay;
    state.vy *= decay;
    if (Math.abs(state.vx) < 2) state.vx = 0;
    if (Math.abs(state.vy) < 2) state.vy = 0;
    visualX = Math.max(0, Math.min(innerWidth, visualX));
    visualY = Math.max(0, Math.min(innerHeight, visualY));
}

function smooth01(value) {
    const amount = Math.max(0, Math.min(1, value));
    return amount*amount*(3-2*amount);
}

function recordPointer(x, y, now) {
    const previousSample = cursorSamples[cursorSamples.length-1];
    if (!previousSample || previousSample.x !== x || previousSample.y !== y) {
        cursorSamples.push({x, y, t: now});
    }
    while (cursorSamples.length > 2 && now-cursorSamples[0].t > 220) cursorSamples.shift();
}

function pointerSpeedAt(now) {
    while (cursorSamples.length > 2 && now-cursorSamples[0].t > 220) cursorSamples.shift();
    if (cursorSamples.length < 2 || now-cursorSamples[cursorSamples.length-1].t > 120) return 0;
    let path = 0;
    for (let index = 1; index < cursorSamples.length; index++) {
        const before = cursorSamples[index-1], after = cursorSamples[index];
        path += Math.hypot(after.x-before.x, after.y-before.y);
    }
    const duration = cursorSamples[cursorSamples.length-1].t-cursorSamples[0].t;
    return duration > 16 ? path/(duration/1000) : 0;
}

function beginSpeechless(now, p) {
    speechless = {
        started: now,
        fromPose: CatClips.tools.clone(p.pose),
        lastPose: null,
        exiting: false,
        exitStarted: 0,
        exitFromPose: null,
        stopSince: null,
        vx: visualVelocityX,
        vy: visualVelocityY
    };
    catchupFailedSince = null;
    cancelIdleGroom();
    syncSleepTune();
}

function requestSpeechlessExit(now) {
    if (!speechless || speechless.exiting) return;
    speechless.exiting = true;
    speechless.exitStarted = now;
    speechless.exitFromPose = CatClips.tools.clone(speechless.lastPose || speechless.fromPose);
    catchupFailedSince = null;
}

function updateSpeechlessState(now, p) {
    const speed = pointerSpeedAt(now);
    if (!speechless) {
        const lag = lastMove ? Math.hypot(lastMove.x-visualX, lastMove.y-visualY) : 0;
        const cannotCatch = !held && speed > catchupSpeedLimit && lag > catchupLagLimit;
        if (!cannotCatch) {
            catchupFailedSince = null;
            return;
        }
        if (catchupFailedSince == null) catchupFailedSince = now;
        if (now-catchupFailedSince >= catchupFailureMs) beginSpeechless(now, p);
        return;
    }
    if (speechless.exiting) {
        if (now-speechless.exitStarted >= speechlessBlendMs) {
            speechless = null;
            syncSleepTune();
        }
        return;
    }
    if (actionStates.has(p.state)) {
        requestSpeechlessExit(now);
        return;
    }
    if (speed < pointerStopSpeed) {
        if (speechless.stopSince == null) speechless.stopSince = now;
        if (now-speechless.stopSince >= pointerStopMs) requestSpeechlessExit(now);
    } else {
        speechless.stopSince = null;
    }
}

function speechlessRenderState(now, p) {
    const elapsed = (now-speechless.started)/1000;
    const target = SpeechlessPreview.holdPoseAt(elapsed);
    const enter = smooth01((now-speechless.started)/speechlessBlendMs);
    let pose = CatPose.lerp(speechless.fromPose, target, enter);
    let eyes = SpeechlessPreview.holdExpressionAt(elapsed);
    let dots = SpeechlessPreview.holdDotsAt(elapsed);
    if (speechless.exiting) {
        const exit = smooth01((now-speechless.exitStarted)/speechlessBlendMs);
        pose = CatPose.lerp(speechless.exitFromPose, p.pose, exit);
        eyes *= 1-exit;
        dots = dots.map(amount => amount*(1-exit));
    }
    speechless.lastPose = pose;
    return {pose, eyes, dots};
}

function eyeProjector(rig, azimuth, elevation) {
    const radii = [26, 20, 21.5];
    const sinAz = Math.sin(azimuth), cosAz = Math.cos(azimuth);
    const cosEl = Math.cos(elevation), sinEl = Math.sin(elevation);
    let h = sinAz*cosEl, p = sinEl, t = cosAz*cosEl;
    const scale = 1/Math.hypot(h/radii[0], p/radii[1], t/radii[2]);
    h *= scale;
    p *= scale;
    t *= scale;
    let nx = h/radii[0]**2, ny = p/radii[1]**2, nz = t/radii[2]**2;
    const normalLength = Math.hypot(nx, ny, nz) || 1;
    nx /= normalLength;
    ny /= normalLength;
    nz /= normalLength;
    let tx = nz, ty = 0, tz = -nx;
    const tangentLength = Math.hypot(tx, ty, tz) || 1;
    tx /= tangentLength;
    ty /= tangentLength;
    tz /= tangentLength;
    const vx = ny*tz-nz*ty, vy = nz*tx-nx*tz, vz = nx*ty-ny*tx;
    return (horizontal, vertical) => {
        let x = h+tx*horizontal+vx*vertical;
        let y = p+ty*horizontal+vy*vertical;
        let z = t+tz*horizontal+vz*vertical;
        const surface = 1/Math.hypot(x/radii[0], y/radii[1], z/radii[2]);
        x *= surface;
        y *= surface;
        z *= surface;
        return CatRig.project(rig._.hp(x, y, z));
    };
}

function drawSpeechlessEyes(target, pose, scale, amount) {
    const expression = Math.max(0, Math.min(1, amount));
    if (expression <= .01) return;
    const rig = CatRig.solve(pose);
    const coat = CatRig.COATS[CatRig.coat];
    const maskAmount = Math.max(0, Math.min(1, (expression-.52)/.20));
    const maskSmooth = maskAmount*maskAmount*(3-2*maskAmount);
    const lineAmount = Math.max(0, Math.min(1, (expression-.68)/.22));
    const lineSmooth = lineAmount*lineAmount*(3-2*lineAmount);
    target.save();
    target.lineCap = 'round';
    for (const side of [-1, 1]) {
        const center = eyeProjector(rig, side*.485, .12)(0, 0);
        const centerX = 150+center.x*scale, centerY = 190+center.y*scale;
        target.globalAlpha = maskSmooth;
        target.fillStyle = coat.fur;
        target.beginPath();
        target.ellipse(centerX, centerY, 7.2*scale, 4.3*scale, 0, 0, Math.PI*2);
        target.fill();
        target.globalAlpha = lineSmooth;
        target.strokeStyle = coat.lid;
        target.lineWidth = 1.65*scale;
        target.beginPath();
        target.moveTo(centerX-5.15*scale*lineSmooth, centerY);
        target.lineTo(centerX+5.15*scale*lineSmooth, centerY);
        target.stroke();
    }
    target.restore();
}

function drawSpeechDots(pose, scale, dots, now) {
    if (!dots.some(amount => amount > .01)) return;
    const rig = CatRig.solve(pose);
    const head = CatRig.project(rig.head);
    const centerX = 150+(head.x+22.7)*scale;
    const centerY = 190+(head.y-44)*scale;
    ctx.save();
    ctx.lineCap = 'round';
    for (let index = 0; index < dots.length; index++) {
        const amount = Math.max(0, Math.min(1, dots[index]));
        if (amount <= .01) continue;
        const pulse = .5+.5*Math.sin(now*.0056-index*.9);
        const radius = 2.33*scale*amount*(1+.045*pulse);
        const x = centerX+(index-1)*7.67*scale;
        const y = centerY-.27*scale*pulse*amount;
        ctx.shadowColor = 'rgba(0,0,0,.32)';
        ctx.shadowBlur = 7*scale;
        ctx.shadowOffsetY = 2*scale;
        ctx.fillStyle = '#050505';
        ctx.strokeStyle = '#F7F7F3';
        ctx.lineWidth = 1.07*scale;
        ctx.beginPath();
        ctx.arc(x, y, radius, 0, Math.PI*2);
        ctx.fill();
        ctx.shadowColor = 'transparent';
        ctx.stroke();
    }
    ctx.restore();
}

function groomDuration(name) {
    return name === 'lickPaw' ? FirstBasedSeatedPreview.duration : EarScratchPreview.duration;
}

function syncSleepTune() {
    if (!cat) return;
    cat._.TUNE.sitAfter = 2;
    const suspended = !!speechless || !!grooming || groomSettleUntil > performance.now();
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
    if (cat && cat.state === 'sit' && !speechless && !grooming && !groomSettleUntil) {
        groomSitStart = performance.now();
        buildGroomPlan();
    }
    syncSleepTune();
}
function input(x,y,coat,scale,action,dx,dy) {
    const now = performance.now();
    const pointerMoved = !lastMove || x!==lastMove.x || y!==lastMove.y;
    if (pointerMoved) recordPointer(x,y,now);
    if (action && action !== 'appear' && speechless && !speechless.exiting) {
        requestSpeechlessExit(now);
    }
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
    visualReady = false;
    visualVelocityX = visualVelocityY = 0;
    speechless = null;
    catchupFailedSince = null;
    cursorSamples.length = 0;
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
