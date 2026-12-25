(function () {
  'use strict';

  const D = CatPose.DEG;
  const duration = 3.2;
  const sit = CatClips.clips.sit.pose(0);
  const copy = CatClips.tools.clone;

  function key(overrides) {
    return CatPose.merge(copy(sit), overrides);
  }

  const settle = key({
    root: { yaw: 0 },
    head: { x: 0, y: 50, z: 22, yaw: .03, pitch: 0, roll: 0 },
    tail: { side: 2.08, curlSide: -1.84, curlUp: .12 },
    eyes: { open: 1, happy: 0 },
    mouth: { open: 0 }
  });

  const flatten = key({
    root: { yaw: 0 },
    head: { x: 0, y: 50.7, z: 22.4, yaw: .02, pitch: -1.5 * D, roll: 1.2 * D },
    earL: { pitch: 4 * D, splay: 10 * D },
    earR: { pitch: 4 * D, splay: 4 * D },
    tail: { side: 2.08, curlSide: -1.82, curlUp: .06, wave: .01 },
    eyes: { open: 1, happy: 0 },
    mouth: { open: 0 }
  });

  const deadpan = key({
    root: { yaw: 0 },
    head: { x: 0, y: 50.2, z: 22.5, yaw: .015, pitch: -2 * D, roll: 1.4 * D },
    earL: { pitch: 5 * D, splay: 11 * D },
    earR: { pitch: 5 * D, splay: 4 * D },
    tail: { side: 2.08, curlSide: -1.81, curlUp: .05, wave: .008 },
    eyes: { open: 1, happy: 0 },
    mouth: { open: 0 }
  });

  const keys = [
    [0.00, settle, '坐着'],
    [0.18, settle, '逐渐无语'],
    [0.42, flatten, '两眼变成横线'],
    [0.70, deadpan, '……'],
    [2.34, deadpan, '保持无语'],
    [2.62, settle, '恢复'],
    [duration, settle, '完成']
  ];

  function clamp(value) {
    return Math.max(0, Math.min(1, value));
  }

  function smooth(value) {
    const t = clamp(value);
    return t * t * (3 - 2 * t);
  }

  function easeOutBack(value) {
    const t = clamp(value);
    const c1 = 1.70158;
    const c3 = c1 + 1;
    return 1 + c3 * Math.pow(t - 1, 3) + c1 * Math.pow(t - 1, 2);
  }

  function expressionAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    return holdExpressionAt(t) * (1 - smooth((t - 2.42) / .20));
  }

  function holdExpressionAt(time) {
    return smooth((Math.max(0, time) - .16) / .23);
  }

  function holdDotsAt(time) {
    const elapsed = Math.max(0, time) - .34;
    if (elapsed < 0) return [0, 0, 0];
    const phase = elapsed % 1.48;
    const fade = 1 - smooth((phase - 1.04) / .25);
    return [0.02, 0.20, 0.38].map(start => smooth((phase - start) / .18) * fade);
  }

  function dotsAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    const enter = smooth((t - .34) / .18);
    const exit = 1 - smooth((t - 2.38) / .19);
    return {
      alpha: enter * exit,
      scale: 1 - .08 * smooth((t - 2.38) / .19),
      dots: holdDotsAt(t)
    };
  }

  function holdPoseAt(time) {
    const t = Math.max(0, time);
    const active = Math.min(.70, t);
    let index = 0;
    while (index < 4 && active > keys[index + 1][0]) index++;
    const from = keys[index];
    const to = keys[index + 1];
    const amount = smooth((active - from[0]) / Math.max(.0001, to[0] - from[0]));
    const pose = CatPose.lerp(from[1], to[1], amount);
    pose.eyes.open = 1 - holdExpressionAt(t);
    pose.eyes.happy = 0;
    pose.mouth.open = 0;
    pose.tail.wave = .008 + .006 * Math.sin(t * 2.1);
    pose.tail.phase += t * .28;
    return pose;
  }

  function poseAt(time) {
    const t = Math.max(0, Math.min(duration, time));
    let index = 0;
    while (index < keys.length - 2 && t > keys[index + 1][0]) index++;
    const from = keys[index];
    const to = keys[index + 1];
    const amount = smooth((t - from[0]) / Math.max(.0001, to[0] - from[0]));
    const pose = CatPose.lerp(from[1], to[1], amount);
    const expression = expressionAt(t);
    pose.eyes.open = 1 - expression;
    pose.eyes.happy = 0;
    pose.mouth.open = 0;
    pose.tail.wave = .008 + .006 * Math.sin(t * 2.1);
    pose.tail.phase += t * .28;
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

  window.SpeechlessPreview = {
    duration,
    poseAt,
    phaseAt,
    expressionAt,
    dotsAt,
    holdPoseAt,
    holdExpressionAt,
    holdDotsAt
  };
})();
