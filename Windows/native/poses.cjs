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

function poseAt(key, t, angle) {
    if (key === 'sit' || key === 'idle' || key === 'sleep')
        return resting(key, t, angle);

    // The rig's lieDown includes standing -> sitting. Split once, and
    // meet the same sitting pose on both sides of the stationary interval.
    if (key === 'sitDown') {
        const pose = clips.lieDown.pose(0.28 * t, angle);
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
