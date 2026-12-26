// Capture the unmodified source renderer's two silhouette paths before
// markings. No browser or canvas package is needed for this reference test.
require('../Resources/cat.js');

const motions = ['idle', 'walk', 'run', 'sit', 'lieDown', 'sleep', 'wake',
    'roll', 'stretch', 'spinFall', 'purr360', 'pawLeft', 'pawRight', 'pawBoth'];
const done = Symbol('paths recorded');
function record(pose, coat) {
    const paths = [];
    const ctx = {
        save() {}, translate() {}, scale() {}, closePath() {},
        beginPath() { paths.push([]); },
        moveTo() { paths.at(-1).push([]); },
        quadraticCurveTo(x, y) { paths.at(-1).at(-1).push([x, y]); },
        fill() { if (paths.length === 2) throw done; }
    };
    try {
        CatRig.draw(ctx, pose, {coat, shadow: false, fx: false});
    } catch (error) {
        if (error !== done) throw error;
    }
    if (paths.length !== 2) throw Error('Expected outline and fill');
    return paths;
}

for (const pet of Object.keys(CatRig.COATS)) {
    CatRig.coat = pet;
    CatClips.animal = CatRig.animal;
    for (const name of motions) {
        const clip = CatClips.clips[name];
        const count = clip.frames * (name === 'spinFall' ? 2 : 1);
        // Sweep one full turn per clip, plus three fixed heading/phase pairs.
        const cases = Array.from({length:count}, (_, i) => [i, 2*Math.PI*(i/count - 0.5)]);
        cases.push([0, -Math.PI/4], [Math.floor(count*0.33), Math.PI/2],
                   [Math.floor(count*0.66), Math.PI*0.85]);
        for (const [frame, yaw] of cases) {
            const t = frame / (clip.loop ? count : count-1);
            const pose = name === 'stretch' ? CatClips.stretchAt(t, 24) : clip.pose(t, 0);
            pose.root.yaw += yaw;
            // The original rabbit caches ear pitch during its skull pass.
            if (pet === 'rabbit') record(pose, pet);
            console.log(JSON.stringify({pet, name, t, yaw, paths: record(pose, pet)}));
        }
    }
}
