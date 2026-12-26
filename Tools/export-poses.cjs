// Offline asset authoring only. The macOS build reads the checked-in landmarks.
// Source rig: Resources/cat.js, Cat Cursor by Bitan Paul (@bitan_builds).
const fs = require('node:fs');
const path = require('node:path');
// The public solve() only returns joints. Capture the ellipsoids *after* the
// original floor/squash adjustment and *before* projection to the screen.
// Run the bundled rig in isolation during export, never in the application.
const vm = require('node:vm');
const context = {shapes: []};
let source = fs.readFileSync(path.join(__dirname, '../Resources/cat.js'), 'utf8');
function hook(marker, replacement) {
    if (source.split(marker).length !== 2) throw Error('Rig changed: ' + marker);
    source = source.replace(marker, replacement);
}
hook('t[a]=o,pq[a]', 'globalThis.shapes.push([[Q.x,Q.y,Q.z],[y,G,A],[F,J,X]]);t[a]=o,pq[a]');
hook('YA(e,Q,!1),o.save()', 'YA(e,Q,!1),{groups:IA,skeleton:e,pose:Q};o.save()');
hook('paint:gV,', 'cheeks:Qq,paint:gV,');
hook('paint:_A,', 'cheeks:wA,paint:_A,');
vm.runInNewContext(source, context);
const {CatRig, CatClips} = context;
let layout;

const output = path.join(__dirname, '../Assets/Poses');
fs.mkdirSync(output, {recursive: true});
const vector = p => [p.x, p.y, p.z];
const leg = p => [p.hip, p.knee, p.paw, p.foot, p.toe].map(vector);
function sample(name, phase) {
    const input = name === 'stretch' ? CatClips.stretchAt(phase, 24)
                                   : CatClips.clips[name].pose(phase, 0);
    context.shapes = [];
    const {skeleton:s, pose, groups} = CatRig.draw({}, input);
    const shapes = context.shapes;
    // Dog muzzles have extra sections when the mouth opens. Keep ear and leg
    // indices stable across all frames, collapsing unused sections inside the head.
    if (CatRig.ANIMALS[CatRig.animal].kind === 'dog') {
        const ear = groups.find(g => g.part === 7);
        const gap = 60 - ear.a;
        const filler = [vector(s.head), [1,1,1], [0,0,0]];
        shapes.splice(ear.a, 0, ...Array(gap).fill(filler));
        groups.splice(9, groups.indexOf(ear)-9,
            ...[[52,53],[54,57],[58,59]].map(([a,b]) => ({part:6,a,b,rim:0})));
        for (const g of groups.filter(g => g.part >= 7)) { g.a += gap; g.b += gap; }
    }
    const sections = groups.map(({part,a,b,rim}) => ({part, start:a, end:b, rim}));
    if (layout && JSON.stringify(layout) !== JSON.stringify(sections)) throw Error(name);
    layout = sections;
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
        [pose.shadow.alpha, pose.shadow.scale, 0],
        vector(s.root), [s._.up, pose.root.roll, s._.sl],
        [pose.eyes.lookX, pose.eyes.lookY, pose.eyes.phase],
        vector(s._.back),
        [pose.earL.pitch, pose.earL.splay, pose.rab?.tip || 0],
        [pose.earR.pitch, pose.earR.splay, pose.rab?.nose || pose.ham?.nose || 0],
        ...[s.legFL, s.legFR, s.legBL, s.legBR].map(l => vector(l.dir)),
        ...shapes.flat()
    ];
    if (points.length !== 59 + shapes.length*3 || !points.flat().every(Number.isFinite)) throw Error(name);
    // Keep double precision. Quantizing a paw on a sampling boundary can
    // change which support normal wins and shift the extracted contour.
    return points;
}

for (const [name, model] of Object.entries(CatRig.ANIMALS)) {
    CatRig.coat = name === 'cat' ? 'black' : name;
    CatClips.animal = name;
    layout = null;
    const metadata = {scale: model.scale, skull: model.dim.skull, earMelt: model.earMelt,
                      eye: [model.dim.eyeAz, model.dim.eyeEl, model.dim.eyeR],
                      headScale: model.head, cheeks: model.cheeks?.map(vector),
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
    const data = JSON.stringify({...metadata, sections:layout, clips}).replaceAll(']],[[', ']],\n[[');
    fs.writeFileSync(path.join(output, name + '.json'), data + '\n');
}
