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
        // Seat the front paws on the yarn while the hips drive the back legs.
        const reach = CatClips.stretchAt(t, 24);
        const stride = clips.walk.pose(t, angle);
        for (const name of ['legBL', 'legBR']) {
            const foot = reach[name], step = stride[name];
            foot.z += (step.z + 17) * 0.68;
            foot.y = step.y * 0.76;
            foot.curl = step.curl * 0.72;
        }
        reach.pelvis.x += stride.pelvis.x * 0.60;
        reach.pelvis.roll += stride.pelvis.roll * 0.66;
        reach.pelvis.y += (stride.pelvis.y - 27.4) * 0.44;
        return reach;
    }
    return clips[key].pose(t, angle);
}
module.exports = {poseAt};
