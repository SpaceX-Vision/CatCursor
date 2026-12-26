(() => {
    'use strict';

    const golden = {
        label: 'Golden shaded',
        fur: '#E7CAA5', back: '#C4A486', cream: '#FFF6E5', tip: '#927460',
        rim: '#B58F69', eye: '#92A68E', pupil: '#19211F', lid: '#413028',
        mouth: '#6B3031', spin: [[255, 250, 236], [144, 111, 80]]
    };

    function wash(ctx, p, radius, color, opacity) {
        const fade = ctx.createRadialGradient(p.x, p.y, radius * .25, p.x, p.y, radius);
        fade.addColorStop(0, color);
        fade.addColorStop(1, color + '00');
        ctx.globalAlpha = opacity;
        ctx.fillStyle = fade;
        ctx.fillRect(p.x - radius, p.y - radius, radius * 2, radius * 2);
    }

    // Work inside the rig's silhouette clip. Fade each marking behind nearer
    // body parts, especially the tail when it curls around the sleeping cat.
    function paint(ctx, rig, _pose, g) {
        const alpha = ctx.globalAlpha;
        function shade(point, size, radius, color, strength = 1) {
            const p = g.project(point);
            const gap = p.depth + size - g.depthAt(p.x, p.y, 0);
            const visible = g.smooth(gap, -6, 0);
            if (visible > 0) wash(ctx, p, radius, color, alpha * visible * strength);
        }
        const back = g.back(rig), axis = g.project(back), mid = g.project(rig.spine);
        // Map the gradient to distance along the back axis. As the cat rolls
        // toward the camera the tint should flatten, not pinch into a line.
        const length2 = axis.x * axis.x + axis.y * axis.y;
        if (length2 < .001) {
            ctx.fillStyle = axis.depth > 0 ? golden.back : golden.cream;
        } else {
            const start = (20 - 20 * axis.depth) / length2;
            const end = (-20 - 20 * axis.depth) / length2;
            const band = ctx.createLinearGradient(
                mid.x + axis.x * start, mid.y + axis.y * start,
                mid.x + axis.x * end, mid.y + axis.y * end);
            band.addColorStop(0, golden.back);
            band.addColorStop(.52, golden.fur);
            band.addColorStop(1, golden.cream);
            ctx.fillStyle = band;
        }
        ctx.fillRect(-150, -150, 300, 300);
        shade(g.add(g.spine(rig, .8), back, -18), 5, 29, golden.cream);
        for (const leg of [rig.legFL, rig.legFR, rig.legBL, rig.legBR]) {
            shade(leg.foot, 7, 15, golden.cream, .75);
        }
        const end = g.DIM.tailN;
        shade(rig.tail[end - 3], 7, 19, golden.back);
        shade(rig.tail[end], 6, 16, golden.tip);

        // Only tint the fur. CatRig draws the usual eyes, blinks and mouth.
        const front = g.smooth(g.project(rig.headAxes.z).depth, -.25, .5);
        shade(rig.head, 25, 37, golden.fur);
        shade(g.hp(rig, 0, -16, 16), 6, 24, golden.cream, front);
        ctx.globalAlpha = alpha;
        for (const side of [-1, 0, 1]) {
            const at = g.decal(rig, side * .51, .94);
            ctx.beginPath();
            for (let i = 0; i < 18; i++) {
                const a = i * g.TAU / 18;
                const p = at(Math.cos(a) * 1.9, Math.sin(a) * (side ? 5.8 : 7.3));
                if (p.ok) ctx.lineTo(p.u, p.v);
            }
            ctx.fillStyle = '#9F724D70';
            ctx.fill();
        }
    }

    CatRig.addAnimal('golden', {
        coats: {golden}, head: .87,
        dim: {skull: [28, 22.5, 23], tailLen: 49, tailR0: 7.4, tailR1: 5.5},
        body: {
            pelvis: [19.5, 22], mid: [20, 22], chest: [18.5, 19.5], neck: [14, 16],
            front: [8.4, 7.1], back: [[10, 13], [8, 10]], paw: 5.9, foot: [5.4, 7.5, 5.8]
        },
        paint
    });
})();
