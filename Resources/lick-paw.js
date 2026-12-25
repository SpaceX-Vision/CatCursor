(function () {
  'use strict';

  const D = CatPose.DEG;
  const duration = 3.15;
  const sit = CatClips.clips.sit.pose(0);
  const copy = CatClips.tools.clone;

  function key(overrides) {
    return CatPose.merge(copy(sit), overrides);
  }

  const settle = key({
    head: { yaw: .38, pitch: 0, roll: .12 },
    tail: { side: 2.15, curlSide: -1.9, curlUp: .12 },
    ears: null
  });

  const prepare = key({
    head: { x: -2, y: 61, z: 10, yaw: .24, pitch: 2 * D, roll: -1 * D },
    legFL: { x: 9.5, y: 20, z: 23, curl: .48 },
    legFR: { z: 17 },
    tail: { lift: 8 * D, side: 1.95, curlUp: 10 * D, curlSide: -1.65 },
    ears: null,
    eyes: { open: 1, happy: .05 }
  });

  const raised = key({
    root: { yaw: 0 },
    head: { x: 1.5, y: 57, z: 9, yaw: 2 * D, pitch: 3 * D, roll: 6 * D },
    legFL: { x: 1.5, y: 43, z: 30, curl: .34 },
    legFR: { z: 16 },
    earL: { pitch: 10 * D, splay: 2 * D },
    earR: { pitch: 10 * D, splay: 2 * D },
    tail: { lift: 35 * D, side: 2.0, curlUp: 20 * D, curlSide: -1.85 },
    eyes: { open: .96, happy: .05 },
    mouth: { open: .08 }
  });

  const contact = key({
    root: { yaw: 0 },
    head: { x: 5.5, y: 55.5, z: 10.5, yaw: -1 * D, pitch: 8 * D, roll: 11 * D },
    legFL: { x: 1.5, y: 43, z: 30, curl: .34 },
    legFR: { z: 16 },
    earL: { pitch: 15 * D, splay: 1 * D },
    earR: { pitch: 8 * D, splay: 4 * D },
    tail: { lift: 38 * D, side: 1.82, curlUp: 26 * D, curlSide: -2.05 },
    eyes: { open: .7, happy: .24 },
    mouth: { open: .82 }
  });

  const away = key({
    root: { yaw: 0 },
    head: { x: 0, y: 56.5, z: 11, yaw: 4 * D, pitch: 4 * D, roll: 3 * D },
    legFL: { x: 1.5, y: 43, z: 30, curl: .34 },
    legFR: { z: 16 },
    earL: { pitch: 9 * D, splay: 5 * D },
    earR: { pitch: 12 * D, splay: 2 * D },
    tail: { lift: 38 * D, side: 1.82, curlUp: 26 * D, curlSide: -2.05 },
    eyes: { open: .9, happy: .11 },
    mouth: { open: .12 }
  });

  const liftedPause = key({
    root: { yaw: 0 },
    head: { x: .8, y: 58, z: 10, yaw: 3 * D, pitch: 1 * D, roll: 4 * D },
    legFL: { x: 1.5, y: 43, z: 30, curl: .34 },
    legFR: { z: 16 },
    earL: { pitch: 7 * D, splay: 3 * D },
    earR: { pitch: 14 * D, splay: 3 * D },
    tail: { lift: 38 * D, side: 1.82, curlUp: 26 * D, curlSide: -2.05 },
    eyes: { open: 1, happy: .04 },
    mouth: { open: .02 }
  });

  const lower = key({
    head: { x: -2, y: 61, z: 10, yaw: .29, pitch: 1 * D, roll: -1 * D },
    legFL: { x: 9.5, y: 17, z: 22, curl: .56 },
    legFR: { z: 17 },
    tail: { lift: 7 * D, side: 2.08, curlUp: 7 * D, curlSide: -1.9 },
    ears: null,
    eyes: { open: 1, happy: 0 },
    mouth: { open: 0 }
  });

  const keys = [
    [0.00, settle, '坐稳'],
    [0.18, prepare, '准备抬爪'],
    [0.48, raised, '抬爪'],
    [0.61, contact, '舔爪 1'],
    [0.75, away, '收回舌头'],
    [0.88, contact, '舔爪 2'],
    [1.03, away, '再次收回'],
    [1.16, contact, '舔爪 3'],
    [1.31, away, '舔完'],
    [1.52, liftedPause, '停顿'],
    [1.95, lower, '放下前爪'],
    [2.36, settle, '坐稳'],
    [duration, settle, '完成']
  ];

  function smooth(t) {
    return t * t * (3 - 2 * t);
  }

  function poseAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    let index = 0;
    while (index < keys.length - 2 && t > keys[index + 1][0]) index++;
    const a = keys[index];
    const b = keys[index + 1];
    const amount = smooth((t - a[0]) / Math.max(.0001, b[0] - a[0]));
    const pose = CatPose.lerp(a[1], b[1], amount);
    const lift = smooth(Math.max(0, Math.min(1, (t - .34) / .14)));
    const lower = smooth(Math.max(0, Math.min(1, (t - 1.52) / .3)));
    const breathing = 1 - lift * (1 - lower);
    const breath = Math.sin(t * Math.PI * 2 / 1.8) * breathing;
    pose.pelvis.y += breath * .16;
    pose.chest.y += breath * .2;
    pose.head.y += breath * .12;
    pose.tail.wave = .035 + .02 * Math.sin(t * 4.2);
    pose.tail.phase += t * 1.3;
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

  window.FirstBasedSeatedPreview = { duration, poseAt, phaseAt };
})();
