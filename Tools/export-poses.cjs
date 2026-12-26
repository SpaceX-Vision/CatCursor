// Offline asset authoring only. The macOS build reads the checked-in landmarks.
// Source rig: Resources/cat.js, Cat Cursor by Bitan Paul (@bitan_builds).
const fs = require('node:fs');
const path = require('node:path');
require('../Resources/cat.js');

const output = path.join(__dirname, '../Assets/Poses');
fs.mkdirSync(output, {recursive: true});
const vector = p => [p.x, p.y, p.z];
const leg = p => [p.hip, p.knee, p.paw, p.foot, p.toe].map(vector);
function sample(name, phase) {
    const pose = name === 'stretch' ? CatClips.stretchAt(phase, 24)
                                   : CatClips.clips[name].pose(phase, 0);
    const s = CatRig.solve(pose);
    // Local coordinates, before camera projection. Layout matches Skeleton in Swift.
    const points = [
        ...[s.pelvis, s.spine, s.chest, s.neck, s.head,
            s.headAxes.x, s.headAxes.y, s.headAxes.z,
            s.earL.base, s.earL.tip, s.earR.base, s.earR.tip].map(vector),
        ...leg(s.legFL), ...leg(s.legFR), ...leg(s.legBL), ...leg(s.legBR),
        ...s.tail.map(vector),
        [pose.eyes.open, pose.eyes.happy, pose.eyes.dizzy],
        [pose.mouth.open, pose.fx.zzz, pose.fx.hearts],
        [pose.fx.stars, pose.fx.impactL, pose.fx.impactR],
        [pose.shadow.alpha, pose.shadow.scale, 0]
    ];
    if (points.length !== 49 || !points.flat().every(Number.isFinite)) throw Error(name);
    return points.map(v => v.map(x => +x.toFixed(3)));
}

for (const [name, model] of Object.entries(CatRig.ANIMALS)) {
    CatRig.coat = name === 'cat' ? 'black' : name;
    CatClips.animal = name;
    const {pelvis, mid, chest} = model.body;
    const metadata = {scale: model.scale, skull: model.dim.skull, body: [pelvis, mid, chest],
                      tail: [model.dim.tailR0, model.dim.tailR1]};
    const clips = {};
    for (const [key, clip] of Object.entries(CatClips.clips)) {
        if (key === 'loading' || key === 'meow') continue;
        const {duration, loop, frames} = clip;
        // Sample rapid spins more densely to keep rotating joints moving in an arc.
        const count = key === 'spinFall' ? frames * 2 : frames;
        clips[key] = {duration, loop, frames: Array.from({length: count},
            (_, i) => sample(key, i / (loop ? count : count - 1)))};
    }
    const data = JSON.stringify({...metadata, clips}).replaceAll(']],[[', ']],\n[[');
    fs.writeFileSync(path.join(output, name + '.json'), data + '\n');
}
