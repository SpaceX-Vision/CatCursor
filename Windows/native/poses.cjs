'use strict';
require('../../Resources/cat.js');
const clips = CatClips.clips;

// Idle joints stay on the same world-space contact points. Only secondary
// animation (eyes, tail and the sleep effect) should move at rest.
function resting(key, t, angle) {
    const fixed = clips[key].pose(0, angle);
    if (key === 'sleep') {
        fixed.fx.phase = t;
    } else {
        const anim = clips[key].pose(t, angle);
        fixed.tail = anim.tail;
        fixed.eyes = anim.eyes;
        fixed.earL = anim.earL;
        fixed.earR = anim.earR;
        if (key === 'idle') fixed.head.yaw = anim.head.yaw;
    }
    return fixed;
}

function ease(t) {
    t = Math.min(1, Math.max(0, t));
    return t * t * (3 - 2 * t);
}

// Walk and gallop have different support phases. Align their paw positions
// on a common stride clock before blending joints (never crossfade images).
function gallop(t, angle) {
    const p = clips.run.pose((t + 20 / 48) % 1, angle);
    for (const side of ['L','R']) {
        const fore = p['legF'+side], hind = p['legB'+side];
        fore.z = 17 + (fore.z - 17) * 1.15;
        hind.z = -17 + (hind.z + 17) * 1.23;
        fore.y *= 1.07;
        hind.y *= 1.12;
    }
    return p;
}

function poseAt(key, t, angle) {
    // Match the exact source and destination poses. Releasing a push
    // starts on either supporting hind foot; the forepaws come down in turn.
    if (key === 'unpushL' || key === 'unpushR') {
        const start=poseAt('stretch',key==='unpushL'?0:.5,angle);
        const end=resting('idle',0,angle);
        const p=CatPose.lerp(start,end,ease(t));
        for (const side of ['L','R']) {
            const k='legF'+side;
            const first=(side==='L') === (key==='unpushL');
            const f=ease((t-(first?0:.10))/.86);
            p[k].y=start[k].y*(1-f) + 3*Math.sin(Math.PI*f);
            p[k].z=start[k].z+(end[k].z-start[k].z)*f;
        }
        p.chest.y-=1.5*Math.sin(t*Math.PI);
        return p;
    }
    if (key === 'unroll') {
        // At the end of a complete roll the rig is still curled up.
        const curled=clips.roll.pose(0,angle), standing=resting('idle',0,angle);
        const p=CatPose.lerp(curled,standing,ease(t));
        const feet=CatPose.lerp(curled,standing,ease(t/.74));
        for(const name of ['legBL','legBR','legFL','legFR'])p[name]=feet[name];
        p.head=CatPose.lerp(curled,standing,ease((t-.08)/.92)).head;
        p.eyes.open=1-.65*Math.sin(Math.PI*t)**4;
        return p;
    }
    if (key === 'softStep')
        return CatPose.lerp(resting('idle',0,angle),clips.walk.pose(t,angle),.19);
    if (key === 'step')
        return CatPose.lerp(resting('idle',0,angle),clips.walk.pose(t,angle),0.48);
    if (key === 'run') return gallop(t,angle);
    if (key.startsWith('jog')) {
        const w = Number(key.slice(3)) / 5;
        const pose = CatPose.lerp(clips.walk.pose(t,angle),gallop(t,angle),w);
        const feet = [pose.legFL,pose.legFR,pose.legBL,pose.legBR];
        // Keep a stance foot grounded until the flight phase of a gallop.
        const clearance = Math.min(...feet.map(f=>f.y)) * (1 - ease((w-.55)/.45));
        for (const f of feet) f.y -= clearance;
        return pose;
    }
    if (key === 'wake') {
        // Lift the head once and unfold onto the paws, omitting the long
        // full-body stretch that made a small movement look like a pounce.
        const up = clips.wake.pose(Math.min(t * .64,.31),angle);
        return CatPose.lerp(up, resting('idle',0,angle),ease((t-.18)/.82));
    }
    if (key === 'sit' || key === 'idle' || key === 'sleep')
        return resting(key, t, angle);

    // The rig's lieDown includes standing -> sitting. Split once, and
    // meet the same sitting pose on both sides of the stationary interval.
    if (key === 'sitDown') {
        const pose = clips.lieDown.pose(0.28 * t, angle);
        if (t<.18) return CatPose.lerp(resting('idle',.125,angle),pose,ease(t/.18));
        return CatPose.lerp(pose, resting('sit', 0, angle), ease((t - 0.64) / 0.36));
    }
    if (key === 'lieDown') {
        const pose = clips.lieDown.pose(0.28 + 0.72 * t, angle);
        if (t < 0.16)
            return CatPose.lerp(resting('sit', 0.30, angle), pose, ease(t / 0.16));
        if (t > 0.85) {
            const sleep = resting('sleep', 0, angle);
            sleep.fx = pose.fx;
            sleep.head.y = Math.max(sleep.head.y, pose.head.y);
            return CatPose.lerp(pose, sleep, ease((t - 0.85) / 0.15));
        }
        return pose;
    }
    if (key === 'stretch') {
        // Leave the forepaws outstretched. Each hind paw stays on the
        // ground for 56% of its stride, so there is always a supporting foot.
        const reach = CatClips.stretchAt(t, 24);
        const cycle = 2 * Math.PI * t;
        const plant = 0.56;
        for (const side of [1, -1]) {
            const foot = side === 1 ? reach.legBL : reach.legBR;
            const q = (t + (side === 1 ? 0 : 0.5)) % 1;
            const swing = Math.max(0, (q - plant) / (1 - plant));
            const lift = Math.sin(Math.PI * swing) ** 1.55;
            // Linear ground contact, then a curved swing forward. Keep the
            // contact velocity continuous at both ends of the swing.
            foot.z = -24 + 18.5 * (1 + 2 * (ease(swing) - q) / plant);
            foot.y = 13.5 * lift;
            foot.x = side * (10 + 1.6 * lift);
            foot.curl = 0.86 * lift;
        }
        reach.pelvis.x += 2.0 * Math.sin(cycle);
        reach.pelvis.roll += 0.105 * Math.sin(cycle);
        reach.pelvis.y += 1.25 * (1 - Math.cos(2 * cycle));
        reach.tail.side += 0.10 * Math.sin(cycle - 0.45);
        return reach;
    }
    return clips[key].pose(t, angle);
}
module.exports = {poseAt};
