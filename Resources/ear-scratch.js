(function () {
  'use strict';

  const D = CatPose.DEG;
  const duration = 3.5;
  const sit = CatClips.clips.sit.pose(0);
  const copy = CatClips.tools.clone;

  function key(overrides) {
    return CatPose.merge(copy(sit), overrides);
  }

  const settle = key({
    head: { yaw: .42, pitch: 0, roll: .13 },
    tail: { side: 2.15, curlSide: -1.92, curlUp: .12 },
    eyes: { open: 1, happy: 0 }
  });

  const listen = key({
    head: { x: -2, y: 57, z: 15, yaw: .28, pitch: 4 * D, roll: -5 * D },
    earL: { pitch: 9 * D, splay: 11 * D },
    earR: { pitch: 4 * D, splay: 3 * D },
    tail: { side: 2.08, curlSide: -1.86, curlUp: .16 },
    eyes: { open: 1, happy: .04 }
  });

  const lift = key({
    head: { x: -3, y: 54.5, z: 17, yaw: .24, pitch: 6 * D, roll: -8 * D },
    legFL: { x: 28, y: 38, z: 12, curl: .5 },
    earL: { pitch: 13 * D, splay: 14 * D },
    earR: { pitch: 5 * D, splay: 3 * D },
    tail: { side: 2.02, curlSide: -1.8, curlUp: .2 },
    eyes: { open: 1, happy: .06 }
  });

  const reach = key({
    head: { x: -4, y: 51.5, z: 19, yaw: .18, pitch: 8 * D, roll: -10 * D },
    legFL: { x: 34, y: 53, z: 11, curl: .25 },
    earL: { pitch: 24 * D, splay: 18 * D },
    earR: { pitch: 6 * D, splay: 4 * D },
    tail: { side: 2, curlSide: -1.78, curlUp: .22 },
    eyes: { open: 1, happy: .1 }
  });

  const comb = key({
    head: { x: -4.5, y: 50.5, z: 20, yaw: .15, pitch: 10 * D, roll: -11 * D },
    legFL: { x: 29, y: 58, z: 12, curl: .35 },
    earL: { pitch: 48 * D, splay: 22 * D },
    earR: { pitch: 5 * D, splay: 4 * D },
    tail: { side: 1.96, curlSide: -1.82, curlUp: .28 },
    eyes: { open: 1, happy: .14 }
  });

  const release = key({
    head: { x: -4, y: 52, z: 19, yaw: .2, pitch: 8 * D, roll: -10 * D },
    legFL: { x: 35, y: 53, z: 11, curl: .25 },
    earL: { pitch: -8 * D, splay: 8 * D },
    earR: { pitch: 6 * D, splay: 4 * D },
    tail: { side: 2, curlSide: -1.8, curlUp: .22 },
    eyes: { open: 1, happy: .1 }
  });

  const pause = key({
    head: { x: -2.5, y: 53.5, z: 18, yaw: .25, pitch: 6 * D, roll: -7 * D },
    legFL: { x: 31, y: 49, z: 11, curl: .3 },
    earL: { pitch: 5 * D, splay: 8 * D },
    earR: { pitch: 5 * D, splay: 3 * D },
    tail: { side: 2.04, curlSide: -1.88, curlUp: .18 },
    eyes: { open: 1, happy: .04 }
  });

  const lower = key({
    head: { x: -1, y: 58, z: 14, yaw: .34, pitch: 3 * D, roll: -3 * D },
    legFL: { x: 12, y: 22, z: 18, curl: .5 },
    earL: { pitch: 3 * D, splay: 3 * D },
    earR: { pitch: 2 * D, splay: 2 * D },
    tail: { side: 2.1, curlSide: -1.9, curlUp: .14 },
    eyes: { open: 1, happy: 0 }
  });

  const keys = [
    [0.00, settle, '坐稳'],
    [0.30, listen, '听见痒处'],
    [0.75, lift, '抬前爪'],
    [0.98, reach, '碰到耳朵'],
    [1.15, comb, '挠 1 · 耳朵弯下'],
    [1.48, release, '耳朵回弹'],
    [1.78, comb, '挠 2 · 耳朵弯下'],
    [2.10, release, '耳朵回弹'],
    [3.00, settle, '放下前爪'],
    [3.15, settle, '坐稳'],
    [duration, settle, '完成']
  ];

  function smooth(value) {
    return value * value * (3 - 2 * value);
  }

  function poseAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    let index = 0;
    while (index < keys.length - 2 && t > keys[index + 1][0]) index++;
    const a = keys[index];
    const b = keys[index + 1];
    const progress = (t - a[0]) / Math.max(.0001, b[0] - a[0]);
    // The lowering phase starts moving immediately, then decelerates into sit.
    const amount = b[2] === '放下前爪'
      ? (.45 * progress + 2.1 * progress * progress - 1.55 * progress * progress * progress)
      : smooth(progress);
    const pose = CatPose.lerp(a[1], b[1], amount);
    const scratch =
      Math.exp(-Math.pow((t - 1.15) / .08, 2)) +
      Math.exp(-Math.pow((t - 1.78) / .08, 2));
    pose.earL.pitch += scratch * 3 * D;
    pose.earL.splay += scratch * 3 * D;
    pose.head.roll -= scratch * .8 * D;
    pose.tail.wave = .028 + .014 * Math.sin(t * 4.5);
    pose.tail.phase += t * 1.1;
    return pose;
  }

  function phaseAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    let label = keys[0][2];
    for (const entry of keys) {
      if (t < entry[0]) break;
      label = entry[2];
    }
    return label;
  }

  function eyelidAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    const close = smooth(Math.max(0, Math.min(1, (t - .86) / .10)));
    const open = smooth(Math.max(0, Math.min(1, (t - 2.18) / .16)));
    return {
      amount: close * (1 - open),
      x: 380,
      y: 350,
      angle: .04
    };
  }

  window.EarScratchPreview = { duration, poseAt, phaseAt, eyelidAt };
})();
