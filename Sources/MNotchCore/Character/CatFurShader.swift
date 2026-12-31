/// The Metal program behind `CatRenderer`. It is compiled when the app starts, so building needs no Metal tools.
///
/// A cat is a distance field: a handful of soft shapes melted into each other, in head radii, with the floor at y = 0,
/// x to the right, y up and z toward the viewer. Each pixel walks a ray to the coat, then on through it hair by hair.
enum CatFurShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Cat {
        float4 frame;       // floor point x and y in pixels, pixels per head radius, samples per side
        float4 size;        // width, height, how far the near front paw is raised, 1 = both ears show
        float4 facing;      // body forward x and z, body side x and z
        float4 chest, hip;  // xyz, radius
        float4 pose;        // haunch, how much of the legs shows, pattern
        float4 head;        // xyz, tilt
        float4 headShape;   // half width, half height, yaw, pitch
        float4 muzzle;      // xyz from the head's center, fur length
        float4 ears;        // left lean, right lean, height, seconds
        float4 leg[12];     // joint, knee, foot for back near, back far, front near, front far
        float4 tail[17];
        float4 neck, bell;  // xyz, radius
        float4 colors[11];  // top, bottom, marking, second marking, muzzle, left ear, right ear, sock, tail, tail tip, collar
    };

    enum { TORSO, HEAD, EAR, LEG, TAIL, COLLAR, BELL };

    struct Hit { float d; float fur; float part; float along; };

    static float hash(float3 p) {
        p = fract(p * 0.3183099 + float3(0.1, 0.2, 0.3));
        p *= 17.0;
        return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
    }
    static float noise(float3 p) {
        float3 i = floor(p), f = fract(p);
        f = f * f * (3.0 - 2.0 * f);
        return mix(mix(mix(hash(i), hash(i + float3(1,0,0)), f.x), mix(hash(i + float3(0,1,0)), hash(i + float3(1,1,0)), f.x), f.y),
                   mix(mix(hash(i + float3(0,0,1)), hash(i + float3(1,0,1)), f.x), mix(hash(i + float3(0,1,1)), hash(i + float3(1,1,1)), f.x), f.y), f.z);
    }

    static float2 capsule(float3 p, float3 a, float3 b, float ra, float rb) {
        float3 ab = b - a;
        float t = saturate(dot(p - a, ab) / max(dot(ab, ab), 1e-5));
        return float2(length(p - a - ab * t) - mix(ra, rb, t), t);
    }
    static float ellipsoid(float3 p, float3 r) {
        float k = length(p / r), g = length(p / (r * r));
        return k * (k - 1.0) / max(g, 1e-4);
    }
    /// Melts two shapes together. The nearer one gives the color.
    static Hit melt(Hit a, Hit b, float k) {
        float h = saturate(0.5 + 0.5 * (b.d - a.d) / k);
        Hit r = h > 0.5 ? a : b;
        r.d = mix(b.d, a.d, h) - k * h * (1.0 - h);
        r.fur = mix(b.fur, a.fur, h);
        return r;
    }
    static float3 turnInto(float3 p, float yaw, float pitch) {
        float cp = cos(pitch), sp = sin(pitch), cy = cos(yaw), sy = sin(yaw);
        float3 q = float3(p.x, p.y * cp - p.z * sp, p.y * sp + p.z * cp);
        return float3(q.x * cy - q.z * sy, q.y, q.x * sy + q.z * cy);
    }
    /// From the scene to the head: upright, and a unit ball when divided by the head's half sizes.
    static float3 toHead(constant Cat& cat, float3 p) {
        p -= cat.head.xyz;
        float c = cos(cat.head.w), s = sin(cat.head.w);
        return float3(p.x * c - p.y * s, p.x * s + p.y * c, p.z);
    }
    static float3 earSpace(constant Cat& cat, float3 h, float side, float lean) {
        // The same spot and the same turn as the drawn face, so ears, eyes and hats move as one.
        float3 root = float3(side * 0.56, 0.74, 0.1);
        float cy = cos(cat.headShape.z), sy = sin(cat.headShape.z), cp = cos(cat.headShape.w), sp = sin(cat.headShape.w);
        float3 r = float3(root.x * cy + root.z * sy, root.y, -root.x * sy + root.z * cy);
        r = float3(r.x, r.y * cp + r.z * sp, -r.y * sp + r.z * cp);
        float3 q = h - r * float3(cat.headShape.x, cat.headShape.y, 0.9);
        float c = cos(lean), s = sin(lean);
        q = float3(q.x * c - q.y * s, q.x * s + q.y * c, q.z);
        float turn = cat.headShape.z * 0.7 + side * 0.12;
        c = cos(turn); s = sin(turn);
        q = float3(q.x * c - q.z * s, q.y, q.x * s + q.z * c);
        q.y /= cat.ears.z;
        return q;
    }
    static float ear(float3 q) {
        // A rounded triangle, thin from front to back and hollow in front.
        float t = saturate((q.y + 0.12) / 0.7);
        float halfWidth = mix(0.33, 0.03, pow(t, 1.1));
        float2 e = float2(max(abs(q.x) - halfWidth, 0.0), q.y - clamp(q.y, -0.12, 0.55));
        float z = q.z / 0.6;
        float shell = length(float3(e, max(abs(z) - 0.03, 0.0))) - 0.05;
        float hollow = ellipsoid(q - float3(0, 0.12, 0.16), float3(0.2, 0.34, 0.15));
        return max(shell, -hollow) * 0.75;
    }

    static Hit scene(constant Cat& cat, float3 p) {
        float unit = cat.muzzle.w;
        float3 q = float3(p.x * cat.facing.x + p.z * cat.facing.y, p.y, p.x * cat.facing.z + p.z * cat.facing.w);
        float2 trunk = capsule(q, cat.hip.xyz, cat.chest.xyz, cat.hip.w, cat.chest.w);
        // Longer on the chest and under the belly, like a kitten's.
        float low = saturate(0.5 - (q.y - mix(cat.hip.y, cat.chest.y, trunk.y)) * 1.1);
        Hit r = { trunk.x, unit * (0.85 + 0.5 * low), TORSO, trunk.y };
        Hit bib = { ellipsoid(q - cat.chest.xyz - float3(0.26, 0, 0), float3(0.42, 0.47, 0.46)), unit * 1.6, TORSO, 1.2 };
        r = melt(r, bib, 0.2);
        if (cat.pose.x > 0.02) {
            float3 thigh = float3(cat.hip.x + 0.06, cat.hip.y * 0.9, 0);
            float3 side = q; side.z = abs(side.z);
            Hit haunch = { ellipsoid(side - thigh - float3(0, 0, 0.38), float3(0.56, 0.5, 0.3) * (0.6 + 0.4 * cat.pose.x)), unit, TORSO, -1.0 };
            r = melt(r, haunch, 0.1);
        }
        for (int i = 0; i < 4; i++) {
            float4 a = cat.leg[i * 3], b = cat.leg[i * 3 + 1], c = cat.leg[i * 3 + 2];
            if (a.w < 0.05) continue;
            Hit upper = { capsule(q, a.xyz, b.xyz, a.w, b.w).x, unit * 0.7, LEG, float(i) };
            // A raised paw is round and sits on the end of its leg, one on the floor is flat and points forward.
            float raised = i == 2 ? cat.size.z : 0.0;
            Hit lower = { capsule(q, b.xyz, c.xyz + float3(0, 0.1 * (1.0 - raised), 0), b.w, 0.17).x, unit * 0.5, LEG, float(i) };
            Hit paw = { ellipsoid(q - c.xyz - float3(0.07, 0.14, 0) * (1.0 - raised), mix(float3(0.27, 0.17, 0.21), float3(0.22), raised)), unit * 0.36, LEG, float(i) };
            r = melt(r, melt(melt(upper, lower, 0.08), paw, 0.07), 0.12);
        }
        // Far from the tail or the head, the distance to a ball around it is enough.
        float tailBall = length(q - cat.tail[8].xyz) - 1.5;
        Hit tail = { tailBall > 0.25 ? tailBall : 1e3, tailBall > 0.25 ? 0.0 : unit, TAIL, 0 };
        for (int i = 0; i < 16 && tailBall <= 0.25; i++) {
            float2 s = capsule(q, cat.tail[i].xyz, cat.tail[i + 1].xyz, cat.tail[i].w, cat.tail[i + 1].w);
            Hit link = { s.x, unit * (0.8 + 1.0 * sin((i + s.y) / 16.0 * 2.75)), TAIL, (i + s.y) / 16.0 };
            float seam = i == 0 ? 0.0 : max(0.04 - abs(link.d - tail.d), 0.0) / 0.04;
            float joined = min(link.d, tail.d) - seam * seam * 0.01;
            if (link.d < tail.d) tail = link;
            tail.d = joined;
        }
        r = melt(r, tail, 0.1);

        float3 h = toHead(cat, p);
        float headBall = length(h) - 1.8;
        if (headBall > 0.25) {
            Hit skull = { headBall, 0, HEAD, 0 };
            return headBall < r.d - r.fur ? skull : r;
        }
        float3 shape = float3(cat.headShape.x, cat.headShape.y, 0.92);
        // Fuller cheeks below the eyes.
        float cheek = exp(-pow((h.y + 0.26) / 0.5, 2.0));
        float3 full = abs(h / (shape * float3(0.91 + 0.06 * cheek, 0.95, 0.97 + 0.07 * cheek)));
        float round = pow(pow(full.x, 2.2) + pow(full.y, 2.2) + pow(full.z, 2.2), 1.0 / 2.2);
        Hit skull = { (round - 1.0) * 0.84, unit * (0.9 + 0.5 * cheek * smoothstep(0.2, 0.95, abs(h.x) / shape.x)), HEAD, 0 };
        float3 m = h - cat.muzzle.xyz;
        Hit snout = { min(ellipsoid(m - float3(-0.13, 0, 0), float3(0.24, 0.18, 0.2)), ellipsoid(m - float3(0.13, 0, 0), float3(0.24, 0.18, 0.2))), unit * 0.35, HEAD, 1 };
        skull = melt(skull, snout, 0.1);
        if (cat.size.w > 0.5) {
            Hit left = { ear(earSpace(cat, h, -1, cat.ears.x)), unit * 0.35, EAR, -1 };
            Hit right = { ear(earSpace(cat, h, 1, cat.ears.y)), unit * 0.35, EAR, 1 };
            skull = melt(skull, left, 0.07);
            skull = melt(skull, right, 0.07);
        }
        if (skull.d - skull.fur < r.d - r.fur) r = skull;
        if (cat.neck.w > 0) {
            float3 n = p - cat.neck.xyz;
            float2 ring = float2(length(n.xz * float2(1, 1.05)) - cat.neck.w, n.y + n.z * 0.18);
            Hit band = { length(max(abs(ring) - float2(0.03, 0.07), 0.0)) - 0.04, 0, COLLAR, 0 };
            if (band.d < r.d - r.fur) r = band;
            Hit bell = { length(p - cat.bell.xyz) - cat.bell.w, 0, BELL, 0 };
            if (bell.d < r.d - r.fur) r = bell;
        }
        return r;
    }

    static float outside(constant Cat& cat, float3 p) { Hit h = scene(cat, p); return h.d - h.fur; }

    /// Of the coat's outer edge, which has no jumps where one part covers another. The skin below has.
    static float3 normalAt(constant Cat& cat, float3 p, float e) {
        float2 k = float2(1, -1);
        return normalize(k.xyy * outside(cat, p + k.xyy * e) + k.yyx * outside(cat, p + k.yyx * e) +
                         k.yxy * outside(cat, p + k.yxy * e) + k.xxx * outside(cat, p + k.xxx * e));
    }

    /// Where a hair grows, in the space of the part it grows on, so the coat moves with the cat and never crawls.
    static float3 rootSpace(constant Cat& cat, float3 p, Hit hit) {
        int part = int(hit.part + 0.5);
        if (part == HEAD || part == EAR) return turnInto(toHead(cat, p), cat.headShape.z, cat.headShape.w) + 7.0;
        float3 q = float3(p.x * cat.facing.x + p.z * cat.facing.y, p.y, p.x * cat.facing.z + p.z * cat.facing.w);
        if (part == LEG) {
            int i = int(hit.along + 0.5);
            return q - cat.leg[i * 3 + 2].xyz + float(i) * 3.0;
        }
        if (part == TAIL) {
            float at = hit.along * 16.0;
            int i = min(15, int(at));
            float3 a = cat.tail[i].xyz, b = cat.tail[i + 1].xyz;
            float3 before = i > 0 ? a - cat.tail[i - 1].xyz : b - a, after = i < 15 ? cat.tail[i + 2].xyz - b : b - a;
            float3 d = normalize(mix(before + (b - a), (b - a) + after, at - i));
            float3 o = q - mix(a, b, at - i);
            return float3(hit.along * 2.0, dot(o, float3(-d.y, d.x, 0)), o.z) + 13.0;
        }
        return q - mix(cat.hip.xyz, cat.chest.xyz, 0.5);
    }

    static float band(float x, float width, float soft) { return 1.0 - smoothstep(width - soft, width + soft, abs(x)); }

    static float3 coat(constant Cat& cat, float3 p, Hit hit, float3 n) {
        int part = int(hit.part + 0.5), pattern = int(cat.pose.z + 0.5);
        float3 top = cat.colors[0].rgb, bottom = cat.colors[1].rgb, mark = cat.colors[2].rgb, second = cat.colors[3].rgb;
        float3 white = cat.colors[4].rgb, sock = cat.colors[7].rgb;
        float soft = 0.03 + 0.6 / cat.frame.z;
        float3 q = float3(p.x * cat.facing.x + p.z * cat.facing.y, p.y, p.x * cat.facing.z + p.z * cat.facing.w);
        float wobble = noise(rootSpace(cat, p, hit) * 3.0) - 0.5;
        if (part == COLLAR) return cat.colors[10].rgb;
        if (part == BELL) return float3(1.0, 0.62, 0.12);
        if (part == HEAD || part == EAR) {
            float3 h = toHead(cat, p);
            float3 u = turnInto(h / float3(cat.headShape.x, cat.headShape.y, 0.92), cat.headShape.z, cat.headShape.w);
            u = normalize(u);
            float lon = atan2(u.x, u.z);
            float3 color = mix(bottom, top, smoothstep(-0.75, 0.55, u.y));
            if (part == EAR) {
                float4 own = hit.along < 0 ? cat.colors[5] : cat.colors[6];
                if (own.a > 0.5) color = own.rgb;
                float3 e = earSpace(cat, h, hit.along, hit.along < 0 ? cat.ears.x : cat.ears.y);
                float inner = band(e.x / max(0.03, mix(0.24, 0.02, saturate((e.y + 0.06) / 0.58))), 0.9, 0.25) * step(0.02, e.z) * smoothstep(0.52, 0.4, e.y);
                // Pink skin, with pale down growing out of the lower half.
                float3 skin = mix(float3(0.93, 0.42, 0.44), mix(color, float3(1.0, 0.9, 0.82), 0.6), smoothstep(0.24, 0.0, e.y + wobble * 0.12) * 0.75);
                return mix(color, skin, inner * 0.9);
            }
            if (pattern == 1) {
                float m = band(lon, 0.075, soft) * smoothstep(0.52, 0.62, u.y);
                m = max(m, band(abs(lon) - 0.36 - (u.y - 0.7) * 0.25, 0.085, soft) * smoothstep(0.44, 0.58, u.y));
                m = max(m, band(u.y + 0.02 + wobble * 0.08, 0.055, soft) * smoothstep(0.92, 1.12, abs(lon)));
                m = max(m, band(u.y + 0.27 + wobble * 0.08, 0.055, soft) * smoothstep(0.98, 1.18, abs(lon)));
                color = mix(color, mark, m * 0.92);
            } else if (pattern == 3) {
                float3 f = normalize(float3(0, -0.12, 1));
                color = mix(color, mark, (1.0 - smoothstep(0.3, 0.86, acos(clamp(dot(u, f), -1.0, 1.0)) + wobble * 0.2)) * 0.85);
            } else if (pattern == 4) {
                color = mix(color, mark, 1.0 - smoothstep(0.62 - soft, 0.62 + soft, length(u - normalize(float3(-0.7, 0.75, 0.55))) + wobble * 0.25));
                color = mix(color, second, 1.0 - smoothstep(0.6 - soft, 0.6 + soft, length(u - normalize(float3(0.75, 0.72, 0.5))) + wobble * 0.25));
            }
            if (cat.colors[4].a > 0.5) {
                float3 m = (h - cat.muzzle.xyz);
                float patch = 1.0 - smoothstep(0.9, 1.15, length(float2(m.x / 0.4, (m.y + 0.06) / 0.27)) + wobble * 0.3);
                if (pattern == 2) patch = max(patch, band(lon, 0.05 + 0.32 * saturate(0.45 - u.y), soft * 1.5) * smoothstep(0.62, 0.4, u.y));
                color = mix(color, white, patch * smoothstep(-0.05, 0.2, h.z));
            }
            // Rosy cheeks under the eyes.
            float blush = exp(-pow((abs(lon) - 0.78) / 0.2, 2.0) - pow((u.y + 0.33) / 0.13, 2.0));
            color = mix(color, color * float3(1.0, 0.56, 0.54) + float3(0.12, 0.01, 0.02), blush * 0.6 * smoothstep(0.08, 0.4, color.r));
            return color;
        }
        if (part == TAIL) {
            float3 color = cat.colors[8].a > 0.5 ? cat.colors[8].rgb : mix(bottom, top, 0.35);
            if (pattern == 1) color = mix(color, mark, band(fract(hit.along * 5.2 + wobble * 0.1) - 0.5, 0.2, 0.09) * 0.9);
            if (cat.colors[9].a > 0.5) color = mix(color, cat.colors[9].rgb, smoothstep(0.66, 0.82, hit.along + wobble * 0.12));
            return color;
        }
        if (part == LEG) {
            float3 color = mix(bottom, top, 0.25);
            int index = int(hit.along + 0.5);
            float3 foot = cat.leg[index * 3 + 2].xyz;
            float reach = mix(q.y - foot.y, length(q - foot), index == 2 ? cat.size.z : 0.0);
            if (pattern == 1) color = mix(color, mark, band(reach - 0.52, 0.045, soft) * 0.8);
            if (pattern == 3) color = mix(color, mark, 1.0 - smoothstep(0.25, 0.75, reach));
            if (cat.colors[7].a > 0.5) color = mix(color, sock, 1.0 - smoothstep(0.3, 0.36, reach + wobble * 0.1));
            return color;
        }
        float along = (q.x - cat.hip.x) / max(0.3, cat.chest.x - cat.hip.x);
        float height = q.y - mix(cat.hip.y, cat.chest.y, saturate(along));
        float3 color = mix(bottom, top, smoothstep(-0.45, 0.5, height));
        if (pattern == 1) {
            float stripe = band(fract(along * 2.6 + height * 0.35 + wobble * 0.18) - 0.5, 0.16, 0.07);
            color = mix(color, mark, stripe * smoothstep(-0.25, 0.1, height) * 0.9);
        } else if (pattern == 3) {
            color = mix(color, mark, 0.45 * smoothstep(0.5, -0.4, along));
        } else if (pattern == 4) {
            color = mix(color, second, 1.0 - smoothstep(0.5 - soft, 0.5 + soft, length(float2(along + 0.05, height - 0.3)) + wobble * 0.3));
            color = mix(color, mark, 1.0 - smoothstep(0.4 - soft, 0.4 + soft, length(float2(along - 0.75, height - 0.32)) + wobble * 0.3));
        }
        if (cat.colors[4].a > 0.5) {
            float belly = max(smoothstep(-0.2, -0.38, height + wobble * 0.16), smoothstep(0.98, 1.2, along - height * 0.35 + wobble * 0.16));
            color = mix(color, white, belly * (hit.along < -0.5 ? 0.0 : 1.0));
        }
        return color;
    }

    constant float3 sun = float3(-0.4090, 0.7596, 0.5064);

    /// A cool lamp behind the cat, on the side away from the sun: it draws the edge of the coat.
    constant float3 lamp = float3(0.6885, 0.4590, -0.5614);

    /// How much sun and how much sky reaches a point past the rest of the cat.
    static float2 shadowAt(constant Cat& cat, float3 p, float3 n) {
        float shade = 1.0;
        float t = 0.16;
        for (int i = 0; i < 4; i++) {
            float d = scene(cat, p + sun * t).d;
            shade = min(shade, saturate(0.5 + d / (t * 0.7)));
            t += clamp(d, 0.12, 0.4);
        }
        // Two steps out: the near one darkens creases, the far one the space under the chin and the belly.
        float close = saturate(scene(cat, p + n * 0.2).d / 0.2), wide = saturate(scene(cat, p + n * 0.55).d / 0.55);
        return float2(shade, 0.3 + 0.4 * close + 0.3 * wide);
    }

    static float3 light(float3 p, float3 n, float3 hair, float3 color, float height, Hit hit, float shade, float open) {
        float3 view = float3(0, 0, 1);
        // Fur is lit softly all round and glows where light comes through it.
        float lit = saturate(dot(n, sun) * 0.6 + 0.4);
        float sunny = lit * mix(0.45, 1.0, shade);
        float ground = saturate(0.55 + p.y * 0.55);
        float3 sky = mix(float3(0.50, 0.40, 0.62), float3(0.86, 0.92, 1.12), n.y * 0.5 + 0.5);
        float3 result = color * (float3(1.04, 0.97, 0.86) * sunny + sky * 0.42 * open * ground);
        // Light that went through skin and hair comes out warmer, most of all where the sun fades into shadow.
        float fade = sunny * (1.0 - sunny) * 4.0;
        result += color * float3(0.13, 0.05, 0.03) * fade;
        // Light bounced around inside the coat, and up from the floor, keeps shadows colorful instead of gray.
        result += color * sqrt(color) * 0.14 * (1.0 - sunny) + color * float3(0.16, 0.11, 0.08) * saturate(-n.y) * (1.0 - ground * 0.5);
        float edge = pow(1.0 - saturate(dot(n, view)), 2.4);
        result += (color * 0.6 + 0.16) * edge * saturate(n.y * 0.7 + 0.45) * 0.7;
        result += (color * 0.5 + mix(float3(0.30, 0.17, 0.25), float3(0.14, 0.21, 0.33), n.x * 0.5 + 0.5)) * edge * saturate(dot(n, lamp) + 0.45) * saturate(n.y * 1.5 + 0.7) * open * 0.6;
        // Thin ears let the lamp behind them shine through.
        if (abs(hit.part - EAR) < 0.5) result += color * float3(0.34, 0.12, 0.09) * saturate(0.5 - 0.5 * dot(n, lamp));
        if (hit.part > BELL - 0.5) {
            float3 h = normalize(sun + view);
            result = color * (0.35 + 0.75 * lit) + pow(saturate(dot(n, h)), 40.0) * 1.3 + edge * 0.25;
        } else if (hit.part > COLLAR - 0.5) {
            result = color * (0.4 + 0.75 * lit * mix(0.6, 1.0, shade)) + pow(saturate(dot(n, normalize(sun + view))), 16.0) * 0.2;
        } else {
            // Hairs shine across, not along: a white glint from their surface, and a colored one from inside, a bit lower.
            float across = dot(hair, normalize(sun + view));
            float glint = pow(sqrt(saturate(1.0 - across * across)), 26.0), inner = pow(sqrt(saturate(1.0 - pow(across + 0.22, 2.0))), 12.0);
            result += (float3(0.10, 0.095, 0.085) * glint + color * 0.16 * inner) * height * sunny;
            // Deep in the coat it is darker, but in the coat's own color.
            float3 deep = 0.42 + 0.3 * color / max(0.05, max(color.r, max(color.g, color.b)));
            result *= mix(deep, float3(1.1), smoothstep(0.0, 0.85, height));
        }
        return result;
    }

    static float4 trace(constant Cat& cat, float2 at) {
        // A slightly raised camera: the far paws stand a touch higher than the near ones.
        float3 dir = normalize(float3(0, -0.13, -1));
        float3 p = float3(at, 0) - dir * 2.6;
        float t = 0;
        bool found = false;
        for (int i = 0; i < 80; i++) {
            float d = outside(cat, p + dir * t);
            if (d < 0.006) { found = true; break; }
            t += d * 0.86;
            if (t > 5.2) break;
        }
        if (!found) return float4(0);
        float3 q = p + dir * t;
        Hit hit = scene(cat, q);
        float3 n = normalAt(cat, q, 0.05);
        float2 shadow = shadowAt(cat, q, n);
        float shadowed = t;
        float seconds = cat.ears.w;
        // Hairs never get finer than the pixels can show: a small cat grows chunky tufts, a big one single hairs.
        float fine = min(23.0, cat.frame.z * 0.40);
        float3 sum = 0;
        float cover = 0;
        float stride = max(0.012, hit.fur * 0.105);
        for (int i = 0; i < 56 && cover < 0.985; i++) {
            q = p + dir * t;
            hit = scene(cat, q);
            if (hit.d > hit.fur + 0.03) {
                t += max(stride, (hit.d - hit.fur) * 0.8);
                if (t > 5.2) break;
                continue;
            }
            float height = hit.fur > 0.001 ? saturate(hit.d / hit.fur) : 0.0;
            float solid = hit.d < 0.004 || hit.fur < 0.002 ? 1.0 : 0.0;
            // Light and direction change slowly through the coat: look again only after a gap or some way in.
            if (t - shadowed > 0.11 || (solid > 0.5 && t - shadowed > 0.03)) {
                n = normalAt(cat, q, 0.04);
                shadow = shadowAt(cat, q, n);
                shadowed = t;
            }
            // Hairs lean back and down, and stir a little.
            float3 comb = float3(-cat.facing.x * 0.55, -0.65, 0.1);
            if (hit.part > 0.5 && hit.part < 2.5) comb = float3(clamp((q.x - cat.head.x) * 1.4, -1.0, 1.0) * 0.4, -0.5, 0);
            if (int(hit.part + 0.5) == TAIL) {
                int link = min(15, int(hit.along * 16.0));
                float3 way = cat.tail[link + 1].xyz - cat.tail[link].xyz;
                float3 next = link < 15 ? cat.tail[link + 2].xyz - cat.tail[link + 1].xyz : way;
                way = normalize(mix(way, next, hit.along * 16.0 - link));
                comb = float3(way.x * cat.facing.x + way.z * cat.facing.z, way.y, way.x * cat.facing.y + way.z * cat.facing.w) * 0.45;
            }
            comb.x += sin(seconds * 1.7 + q.y * 3.0 + q.x * 2.0) * 0.12;
            // Straight up at the skin, then bending over more and more toward the tip.
            float3 root = q - (n + comb * height * 1.5) * max(hit.d, 0.0);
            float3 hair = normalize(n + comb * height * 3.0);
            float3 seed = rootSpace(cat, root, hit);
            float tuft = noise(seed * fine * 0.42), strand = noise(seed * fine * 1.3 + 31.0);
            // Hairs lean on each other: locks of different lengths, each made of strands that thin out to a tip.
            // Thick wool below, and above it single long hairs that end in nothing: that is what looks fluffy.
            float wool = saturate((0.30 + 0.38 * tuft + 0.22 * strand - height) * 3.4) * 0.6;
            float guard = smoothstep(0.34 + 0.42 * height, 0.62 + 0.42 * height, strand * 0.75 + tuft * 0.42) * (1.0 - height * height) * 0.5;
            float density = solid > 0.5 ? 1.0 : max(wool, guard);
            if (density > 0.01) {
                float3 color = coat(cat, root, hit, n) * (0.83 + 0.24 * strand + 0.14 * tuft);
                float3 c = light(q, n, hair, color, solid > 0.5 && hit.fur < 0.002 ? 1.0 : 0.25 + 0.75 * height, hit, shadow.x, shadow.y);
                sum += (1.0 - cover) * density * c;
                cover += (1.0 - cover) * density;
            }
            t += stride;
        }
        return float4(sum, cover);
    }

    /// One thread per sample, so no pixel keeps the others waiting.
    kernel void drawCat(constant Cat& cat [[buffer(0)]], device half4* samples [[buffer(1)]], uint2 id [[thread_position_in_grid]]) {
        float side = cat.frame.w;
        float2 pixel = (float2(id) + 0.5) / side;
        samples[id.y * uint(cat.size.x * side) + id.x] = half4(trace(cat, float2(pixel.x - cat.frame.x, cat.frame.y - pixel.y) / cat.frame.z));
    }

    /// Averages the samples of each pixel into the picture.
    kernel void shrinkCat(constant Cat& cat [[buffer(0)]], device const half4* samples [[buffer(1)]], device uchar4* image [[buffer(2)]],
                          uint2 id [[thread_position_in_grid]]) {
        uint side = uint(cat.frame.w), width = uint(cat.size.x);
        float4 total = 0;
        for (uint y = 0; y < side; y++) for (uint x = 0; x < side; x++) total += float4(samples[(id.y * side + y) * width * side + id.x * side + x]);
        total /= float(side * side);
        float3 color = total.a > 0.001 ? total.rgb / total.a : float3(0);
        color = color / (1.0 + max(0.0, max(color.r, max(color.g, color.b)) - 0.78) * 0.62);
        color = pow(saturate(color), 1.0 / 2.2);
        // A gentle film curve: a bit more depth in the middle, soft at both ends.
        color = mix(color, color * color * (3.0 - 2.0 * color), 0.28);
        image[id.y * width + id.x] = uchar4(float4(color * total.a, total.a) * 255.0 + 0.5);
    }
    """
}
