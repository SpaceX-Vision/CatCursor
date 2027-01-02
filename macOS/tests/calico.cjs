/* Standalone check of the macOS Motion geometry producer, with no DOM.
 * Run from root: node macOS/tests/calico.cjs
 * Compare existing coats against a local upstream checkout:
 *   node macOS/tests/calico.cjs <upstream animals.js>
 */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const { performance } = require('node:perf_hooks');
const root = path.join(__dirname,'../..');
const geometry = fs.readFileSync(path.join(root,'macOS/Geometry.js'),'utf8');
const yarn = fs.readFileSync(path.join(root,'Resources/yarn.js'),'utf8');
function make(animals) {
    const env = vm.createContext({});
    vm.runInContext('let testSeed=0x12345678; Math.random=()=>((testSeed=Math.imul(testSeed,1664525)+1013904223>>>0)/4294967296)',env);
    for (const source of [animals,yarn,geometry]) vm.runInContext(source,env);
    return vm.runInContext(`({
      render(coat,key,angle,t,size=.78) {
        CatRig.coat=coat;
        CatClips.animal=CatRig.animal;
        const pose=CatClips.clips[key].pose(t,angle);
        pose.root.yaw+=angle;
        const paths=new Paths();
        paths.start(0,0);
        CatRig.draw(paths,pose,{coat,x:150,y:190,scale:size,shadow:false,fx:false});
        if(paths.stack.length)throw Error('Unbalanced graphics state');
        const data=paths.finish();return Array.from(data.subarray(0,data[0]));
      },
      reset: reset,
      motion(...args) {
        const pet=updatePet(...args), ball=ballFrame();
        return [Array.from(pet.subarray(0,pet[0])),Array.from(ball.subarray(0,ball[0]))];
      },
      keys: Object.keys(CatRig.COATS)
    })`,env);
}
const animals = fs.readFileSync(path.join(root,'macOS/animals.js'),'utf8');
const candidate = make(animals);
const baseline = process.argv[2] ? make(fs.readFileSync(process.argv[2],'utf8')) : null;
const arity = [0,0,0,2,2,1,6,0,2,2,0,4,6,6,5,1,3,3,4];
function scan(data) {
    assert.equal(data[0],data.length);
    assert.ok(data.every(Number.isFinite),'Non-finite drawing command');
    const fills = new Set();
    let save=0;
    for(let i=5;i<data.length;){
        const opcode=data[i++];
        assert.ok(Number.isInteger(opcode)&&opcode>0&&opcode<arity.length,'Unknown drawing command '+opcode);
        assert.ok(i+arity[opcode]<=data.length,'Incomplete drawing command');
        if(opcode===1)save++;
        if(opcode===2)assert.ok(--save>=0,'Unbalanced restore');
        if(opcode===16)fills.add(data[i+1]);
        i+=arity[opcode];
    }
    assert.equal(save,0,'Unbalanced save');
    return fills;
}
assert.ok(candidate.keys.includes('calico'),'Coat missing');
const clips=['idle','walk','run','stretch','pawLeft','pawRight','pawBoth','sit','lieDown','sleep','wake','roll','spinFall','purr360'];
const pigments=[0xF2E9DC,0xDD883D,0x282523];
let all=0,triColor=0,maxCommands=0;
for(const key of clips)for(let a=0;a<8;a++)for(const t of [.15,.65]){
    const data=candidate.render('calico',key,a*Math.PI/4,t);
    const fills=scan(data);
    assert.ok(fills.has(pigments[0]),'Base calico fur missing: '+key+' '+a);
    if(pigments.every(c=>fills.has(c)))triColor++;
    all++;
    maxCommands=Math.max(maxCommands,data.length);
}
assert.ok(triColor>=all*.80,'Too few three-color poses: '+triColor+'/'+all);
console.log('Calico geometry:',all,'frames;',triColor,'carry all three pigments;',maxCommands,'max doubles');
if(baseline) {
    let unchanged=0;
    for(const coat of baseline.keys)for(const key of clips)for(const a of [0,Math.PI/2]) {
        assert.deepEqual(Array.from(candidate.render(coat,key,a,.23)),Array.from(baseline.render(coat,key,a,.23)),coat+' changed: '+key);
        unchanged++;
    }
    console.log('Existing',baseline.keys.length,'coats:',unchanged,'byte-equivalent sampled pose buffers');
}
// Mirrors Motion.next argument order and the same action timeline as Tests.swift.
candidate.reset();
let slept=false,turned=false,dragged=false;
for(let i=0;i<315;i++) {
    const x=i<34?400+20*Math.sin(i*Math.PI/6):400;
    const command={100:'up',115:'down',130:'drag',145:'drop'}[i]||'';
    const [pet,ball] = candidate.motion(i*1000/30,1/30,x,400,1200,800,'calico',.78,command,0,0);
    scan(pet);scan(ball);
    slept ||= pet[3]===1;turned ||= pet[4]===1;dragged ||= ball.length>5;
}
assert.ok(slept&&turned&&dragged,'Calico tracking/interaction timeline');
console.log('315 Motion frames: turn, drag and sleep states all reached; buffers valid.');
function perf(coat) {
    const times=[];
    for(let i=0;i<165;i++){
        const t=performance.now();
        candidate.render(coat,'walk',.8,i/165);
        if(i>=35)times.push(performance.now()-t);
    }
    times.sort((a,b)=>a-b);
    return [times[Math.floor(times.length*.5)],times[Math.floor(times.length*.95)]].map(x=>x.toFixed(2));
}
console.log('Local Node generation only [median,p95] ms:', 'black',perf('black'),'calico',perf('calico'));
console.log('PASS');
