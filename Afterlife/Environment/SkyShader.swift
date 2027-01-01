/// The landscape, in Metal. Kept as text and compiled on the phone when it's first needed.
///
/// Two steps. `terrain` traces the mountains once for each screen size and stores their shape.
/// `scene` runs every frame: it lights that stored shape and draws the sky, clouds and water.
enum SkyShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Sky {
        float4 frame, camera, zenith, middle, horizon, light, place, direction, haze, cloudLit, cloudShade, ring, ringLook;
    };
    struct Point { float4 position [[position]]; float2 uv; };

    vertex Point cover(uint id [[vertex_id]]) {
        float2 p = float2((id << 1) & 2, id & 2);
        Point out;
        out.position = float4(p * 2 - 1, 0, 1);
        out.uv = float2(p.x, p.y);
        return out;
    }

    // Noise ---------------------------------------------------------------------------------------

    static float hash(float2 p) {
        float3 q = fract(float3(p.xyx) * 0.1031);
        q += dot(q, q.yzx + 33.33);
        return fract((q.x + q.y) * q.z);
    }

    static float2 hash2(float2 p) {
        float3 q = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
        q += dot(q, q.yzx + 33.33);
        return fract((q.xx + q.yz) * q.zy);
    }

    static float noise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * f * (f * (f * 6 - 15) + 10);
        return mix(mix(hash(i), hash(i + float2(1, 0)), u.x), mix(hash(i + float2(0, 1)), hash(i + 1), u.x), u.y);
    }

    // Value and slope together, which is what lets the terrain wear away like real rock.
    static float3 slopedNoise(float2 p) {
        float2 i = floor(p), f = fract(p);
        float2 u = f * f * f * (f * (f * 6 - 15) + 10), du = 30 * f * f * (f * (f - 2) + 1);
        float a = hash(i), b = hash(i + float2(1, 0)), c = hash(i + float2(0, 1)), d = hash(i + 1);
        return float3(a + (b - a) * u.x + (c - a) * u.y + (a - b - c + d) * u.x * u.y,
                      du * (float2(b - a, c - a) + (a - b - c + d) * u.yx));
    }

    constant float2x2 turn = float2x2(float2(0.8, 0.6), float2(-0.6, 0.8));

    static float fbm(float2 p, int octaves) {
        float sum = 0, size = 0.5;
        for (int i = 0; i < octaves; i++) { sum += size * noise(p); p = turn * p * 2.03 + 17.1; size *= 0.5; }
        return sum;
    }

    // Terrain -------------------------------------------------------------------------------------

    static float height(float2 p, int octaves, float seed) {
        // The valley opens in the middle, so there is somewhere for the light to come from.
        float side = abs(p.x + 0.45 * sin(p.y * 0.35 + 0.6));
        float rise = smoothstep(2.6, 13.0, p.y + side * 1.55);
        float walls = 0.50 + 0.62 * smoothstep(0.2, 4.8, side);
        float2 q = p * 0.42 + float2(seed * 7.3 + 3.7, seed * 3.1 + 11.2);
        float sum = 0, size = 1; float2 slope = 0;
        for (int i = 0; i < octaves; i++) {
            float3 n = slopedNoise(q);
            slope += n.yz;
            sum += size * n.x / (1 + dot(slope, slope));
            size *= 0.5;
            q = turn * q * 2.0;
        }
        float h = sum * 3.0 * rise * walls - 0.16 - 0.35 * (1 - smoothstep(1.5, 4.5, p.y + side * 1.2));
        // Low wooded ground along the shore.
        float shore = smoothstep(-0.05, 0.05, h) * (1 - smoothstep(0.10, 0.34, h));
        if (octaves > 6) h += shore * (0.018 + 0.030 * pow(noise(p * float2(26, 26)), 2) + 0.022 * pow(noise(p * float2(71, 71)), 3));
        return h;
    }

    struct Shape { float4 a [[color(0)]]; float4 b [[color(1)]]; float cover [[color(2)]]; };

    static float3 ray(float2 uv, constant Sky &sky) {
        float aspect = sky.frame.x / sky.frame.y;
        return normalize(float3((uv.x - 0.5) * aspect * 1.10, (uv.y - sky.camera.z) * 1.10, 1.0));
    }
    constant float eye = 0.16;

    // a: surface direction and distance. b: height, shade, and how high the ground rises to the left
    // and to the right, which is all a moving sun needs. cover: 1 on land, so edges can be smooth.
    fragment Shape terrain(Point in [[stage_in]], constant Sky &sky [[buffer(0)]]) {
        float3 origin = float3(0, eye, 0), way = ray(in.uv, sky);
        float seed = sky.frame.w;
        Shape out; out.a = 0; out.b = 0; out.cover = 0;
        float water = way.y < -0.0004 ? -eye / way.y : 1e5;
        float far = min(water, 34.0), t = 0.6, last = 0.6; bool hit = false;
        for (int i = 0; i < 380 && t < far; i++) {
            float3 p = origin + way * t;
            if (p.y > 4.4 && way.y > 0) break;
            float gap = p.y - height(p.xz, 7, seed);
            if (gap < 0.0006 * t) { hit = true; break; }
            last = t;
            t += max(0.004, gap * 0.34);
        }
        if (hit) {
            for (int i = 0; i < 7; i++) {
                float mid = 0.5 * (last + t); float3 p = origin + way * mid;
                if (p.y < height(p.xz, 8, seed)) t = mid; else last = mid;
            }
            float3 p = origin + way * t;
            float e = 0.0016 * t + 0.0015;
            float3 n = normalize(float3(height(p.xz - float2(e, 0), 11, seed) - height(p.xz + float2(e, 0), 11, seed), 2 * e,
                                        height(p.xz - float2(0, e), 11, seed) - height(p.xz + float2(0, e), 11, seed)));
            float around = 0;
            for (int i = 1; i <= 5; i++) {
                float r = 0.05 * float(i * i);
                around += height(p.xz + float2(r, 0), 6, seed) + height(p.xz - float2(r, 0), 6, seed) + height(p.xz + float2(0, r), 6, seed) + height(p.xz - float2(0, r), 6, seed) - 4 * p.y;
            }
            float left = 0, right = 0;
            for (int i = 1; i <= 26; i++) {
                float r = 0.045 * pow(1.16, float(i));
                left = max(left, (height(p.xz + float2(-r, -r * 0.25), 7, seed) - p.y) / r);
                right = max(right, (height(p.xz + float2(r, -r * 0.25), 7, seed) - p.y) / r);
            }
            out.a = float4(n, t);
            out.b = float4(p.y, clamp(1 - around * 0.085, 0.25, 1.15), left, right);
            out.cover = 1;
        }
        return out;
    }

    // Light ---------------------------------------------------------------------------------------

    // Where a direction lands, measured the way the light's position is: across, and up from the water.
    static float2 across(float2 uv, constant Sky &sky) {
        return float2((uv.x - sky.place.x) * sky.frame.x / sky.frame.y, uv.y - sky.camera.z - sky.place.y);
    }

    static float3 air(float2 uv, constant Sky &sky) {
        float up = max(0.0, uv.y - sky.camera.z) / (1 - sky.camera.z);
        float3 color = mix(sky.horizon.rgb, sky.middle.rgb, smoothstep(0.0, 0.42, pow(up, 0.82)));
        color = mix(color, sky.zenith.rgb, smoothstep(0.22, 1.0, up));
        float d = length(across(uv, sky) * float2(0.85, 1.25));
        // Light scatters widest near the horizon and stays tight up high.
        float low = exp(-up * 3.2);
        color += sky.light.rgb * (0.16 * exp(-d * 4.2) * (0.35 + low) + 0.22 * exp(-d * 15.0)) * (sky.place.w > 0.5 ? 0.55 : 1.0);
        return color;
    }

    static float3 disc(float2 uv, constant Sky &sky) {
        float2 p = across(uv, sky);
        float d = length(p), r = sky.light.w, soft = 1.6 / sky.frame.y;
        float edge = 1 - smoothstep(r - soft, r + soft, d);
        float moon = saturate(sky.place.w);
        // The sun has no hard rim: it burns out from the middle.
        float3 sun = sky.light.rgb * (2.2 * (1 - smoothstep(r * 0.55, r * 1.25, d)) + 0.55 * exp(-d / (r * 1.7)));
        // A three-quarter moon with faint seas.
        float2 q = p / r;
        float3 n = float3(q, sqrt(max(0.0, 1 - dot(q, q))));
        float face = smoothstep(-0.12, 0.42, dot(n, normalize(float3(-0.62, 0.22, 0.62))));
        float seas = 0.80 + 0.32 * fbm(q * 2.1 + 4.0, 4) - 0.18 * smoothstep(0.45, 0.62, fbm(q * 1.3 + 9.0, 3));
        float3 pale = float3(1.0, 0.985, 0.95) * (0.030 + 1.05 * face) * seas * edge;
        return mix(sun, pale, moon);
    }

    static float3 stars(float2 uv, constant Sky &sky) {
        if (sky.middle.w < 0.01) return 0;
        float2 p = (uv - float2(0.5, 0)) * float2(sky.frame.x / sky.frame.y, 1);
        float up = saturate((uv.y - sky.camera.z) / (1 - sky.camera.z));
        float3 sum = 0;
        for (int layer = 0; layer < 3; layer++) {
            float cells = layer == 0 ? 30.0 : layer == 1 ? 64.0 : 118.0;
            float2 q = p * cells + float(layer) * 31.7, id = floor(q), f = fract(q);
            float2 r = hash2(id);
            float bright = hash(id + 7.7);
            float keep = layer == 0 ? 0.80 : layer == 1 ? 0.72 : 0.66;
            if (bright < keep) continue;
            float power = pow((bright - keep) / (1 - keep), 2.6);
            float d = length(f - (0.18 + 0.64 * r));
            float width = max((layer == 0 ? 0.026 : layer == 1 ? 0.040 : 0.062) * (0.7 + 0.6 * power), 0.75 * cells / sky.frame.y);
            float beat = 0.84 + 0.16 * sin(sky.frame.z * (0.5 + 1.7 * r.x) + 40 * r.y);
            float3 tint = mix(float3(0.72, 0.82, 1.0), float3(1.0, 0.88, 0.74), smoothstep(0.55, 1.0, r.x));
            sum += tint * exp(-d * d / (width * width)) * (0.10 + 1.25 * power) * beat;
        }
        // The Milky Way, just enough to notice on a second look.
        float band = exp(-pow((p.x * 0.80 + (uv.y - 0.78) * 0.62) * 4.6, 2.0));
        float dust = fbm(p * 7.0 + 3.0, 5);
        sum += float3(0.20, 0.25, 0.40) * band * smoothstep(0.30, 0.80, dust) * 0.30;
        return sum * sky.middle.w * smoothstep(0.02, 0.38, up);
    }

    static float3 aurora(float2 uv, constant Sky &sky) {
        if (sky.horizon.w < 0.01) return 0;
        float t = sky.frame.z * 0.022;
        float up = (uv.y - sky.camera.z) / (1 - sky.camera.z);
        float x = uv.x * sky.frame.x / sky.frame.y;
        float3 sum = 0;
        for (int i = 0; i < 2; i++) {
            float k = float(i);
            float fold = fbm(float2(x * 2.4 + k * 5.0 + t, t * 0.7 + k * 3.0), 4);
            float base = 0.24 + 0.15 * k + 0.32 * (fold - 0.5);
            float lift = up - base;
            float rays = 0.55 + 0.75 * noise(float2((x + fold * 0.42) * 46.0, t * 5.0 + k * 9.0)) * noise(float2((x + fold * 0.42) * 13.0, t * 3.0));
            float curtain = smoothstep(-0.012, 0.030, lift) * exp(-max(0.0, lift) * (7.5 + 3.0 * k)) * rays;
            curtain *= smoothstep(0.30, 0.62, fbm(float2(x * 1.6 - t * 1.3 + k * 7.0, 2.0 + k), 3));
            sum += mix(float3(0.10, 0.62, 0.48), float3(0.36, 0.27, 0.72), smoothstep(0.02, 0.30, lift)) * curtain;
        }
        return sum * sky.horizon.w * 0.62;
    }

    // Color in rgb, how much sky it hides in a.
    static float4 clouds(float2 uv, constant Sky &sky, int octaves) {
        float up = uv.y - sky.camera.z;
        if (up < 0.004) return 0;
        float aspect = sky.frame.x / sky.frame.y;
        // A flat layer seen from below: it stretches out and thins toward the horizon.
        float2 plane = float2((uv.x - 0.5) * aspect / (up + 0.30), 0.62 / (up + 0.24));
        float2 drift = float2(sky.frame.z * 0.0060, sky.frame.z * 0.0016);
        float2 q = plane * 1.75 + drift + sky.frame.w;
        float2 warp = float2(fbm(q * 1.3 + 4.1, 3), fbm(q * 1.3 + 9.7, 3)) - 0.45;
        float body = fbm(q * 1.55 + warp * 0.95, octaves);
        float cover = sky.cloudLit.w;
        float density = smoothstep(1.02 - cover, 1.36 - cover, body * 1.34);
        // One look toward the light tells which side is bright.
        float2 toward = normalize(float2(sky.place.x - uv.x, (sky.place.y - up) * 0.7) + 1e-4) * float2(0.16, -0.10);
        float ahead = fbm((q + toward) * 1.55 + warp * 0.95, max(3, octaves - 2));
        float lit = saturate(0.52 + (body - ahead) * 3.4 + (0.55 - density) * 0.42);
        float d = length(across(uv, sky));
        float3 color = mix(sky.cloudShade.rgb, sky.cloudLit.rgb, lit);
        color += sky.light.rgb * exp(-d * 7.0) * (1 - density) * 0.55;
        // High, thin streaks.
        float2 s = plane * float2(1.3, 3.4) + drift * 1.7 + 21.0;
        float wisp = smoothstep(0.50, 0.92, fbm(s + fbm(s * 0.7, 3) * 1.2, 4) * 1.35) * 0.30 * smoothstep(0.10, 0.30, up);
        // The top of the sky stays open. Words live there.
        float open = 1 - 0.86 * smoothstep(0.24, 0.52, up);
        float hide = max(density * 0.92, wisp) * smoothstep(0.004, 0.10, up) * open;
        return float4(mix(sky.cloudLit.rgb, color, saturate(density * 2.0)), hide);
    }

    static float3 ground(float4 a, float4 b, float2 uv, constant Sky &sky) {
        float3 n = normalize(a.xyz), sun = sky.direction.xyz;
        float distance = a.w, y = b.x;
        float rise = sun.y / max(0.05, length(sun.xz));
        float wall = mix(b.z, b.w, smoothstep(-0.25, 0.25, sun.x));
        float open = smoothstep(-0.10, 0.16, rise - wall);
        float bare = smoothstep(0.42, 0.72, n.y);
        float snowline = 0.98 + 0.30 * (b.y - 0.8);
        float snow = smoothstep(snowline - 0.20, snowline + 0.34, y) * smoothstep(0.46, 0.68, n.y);
        float woods = 1 - smoothstep(0.16, 0.52, y);
        float3 rock = mix(float3(0.085, 0.082, 0.092), float3(0.150, 0.140, 0.138), bare);
        rock = mix(rock, float3(0.020, 0.034, 0.030), woods * 0.92);
        rock = mix(rock, float3(0.78, 0.82, 0.90), snow);
        float direct = saturate(dot(n, sun)) * open;
        float3 skyLight = mix(sky.horizon.rgb, sky.zenith.rgb * 1.35 + sky.middle.rgb * 0.30, 0.55) * (0.50 + 0.50 * n.y) * b.y;
        float3 color = rock * (sky.light.rgb * direct * 1.75 + skyLight * 0.92);
        // Snow lets a little light through when it stands against the sun.
        color += sky.light.rgb * snow * pow(saturate(1 - abs(n.z)), 3.0) * 0.035;
        // Air between here and there. It glows toward the light.
        float d = length(across(uv, sky));
        float3 veil = mix(sky.haze.rgb, air(float2(uv.x, sky.camera.z + 0.02), sky), 0.42) + sky.light.rgb * 0.18 * exp(-d * 4.6);
        float thick = 1 - exp(-pow(distance * sky.haze.w, 1.35) * exp(-y * 0.30));
        float bank = sky.direction.w * exp(-max(0.0, y) * 8.5) * (1 - exp(-distance * 0.24));
        bank *= 0.40 + 1.05 * fbm(float2(uv.x * 5.0 + sky.frame.z * 0.010, distance * 0.45 + sky.frame.z * 0.004), 3);
        return mix(color, veil, saturate(thick + bank * 0.92 * (1 - thick)));
    }

    // Everything above the water, for the picture itself and for its reflection.
    static float3 above(float2 uv, texture2d<float> shape, texture2d<float> detail, texture2d<float> land, sampler tap, constant Sky &sky, int octaves, bool isMirror) {
        float2 look = float2(uv.x, 1 - uv.y);
        float cover = land.sample(tap, look).r;
        float3 color = 0;
        if (cover < 0.995) {
            color = air(uv, sky);
            float4 cloud = clouds(uv, sky, octaves);
            color += (stars(uv, sky) * (isMirror ? 0.5 : 1.0) + aurora(uv, sky)) * (1 - cloud.a);
            color += disc(uv, sky) * (1 - cloud.a * 0.86);
            color = mix(color, cloud.rgb, cloud.a);
        }
        // Dividing by the cover undoes the blend with empty neighbors, so ridges stay clean.
        if (cover > 0.005) color = mix(color, ground(shape.sample(tap, look) / cover, detail.sample(tap, look) / cover, uv, sky), cover);
        return color;
    }

    // Luminous ring -------------------------------------------------------------------------------

    static float3 halo(float2 uv, constant Sky &sky) {
        if (sky.ringLook.x < 0.004) return 0;
        float2 p = (uv - sky.ring.xy) * float2(sky.frame.x / sky.frame.y, 1);
        float r = length(p), turnAt = fract(atan2(p.x, p.y) / 6.2831853 + 1.0), done = sky.ring.w, size = sky.ring.z;
        float end = done * 6.2831853;
        float2 tip = size * float2(sin(end), cos(end));
        // Distance to the lit part of the ring itself, so the glow wraps around both ends.
        float off = turnAt <= done ? abs(r - size) : min(length(p - float2(0, size)), length(p - tip));
        float along = turnAt <= done ? turnAt : (length(p - float2(0, size)) < length(p - tip) ? 0.0 : done);
        float3 tint = mix(float3(0.22, 0.80, 0.66), float3(0.55, 0.42, 1.0), smoothstep(0.0, 0.62, along));
        tint = mix(tint, float3(1.0, 0.52, 0.28), smoothstep(0.62, 0.86, along));
        // Comes back to where it began, so a finished ring has no visible join.
        tint = mix(tint, float3(0.22, 0.80, 0.66), smoothstep(0.86, 1.0, along));
        float3 sum = tint * (0.0016 / (off + 0.0030) + 0.16 * exp(-off * 22.0)) * step(0.0005, done);
        sum += float3(0.5, 0.6, 0.8) * 0.010 / (1 + abs(r - size) * 260.0);
        // The leading edge is the brightest point.
        float head = length(p - tip);
        sum += mix(tint, float3(1), 0.55) * (0.0011 / (head * head * 18.0 + 0.0006)) * 0.30 * step(0.001, done);
        for (int i = 0; i < int(sky.ringLook.y); i++) {
            float k = float(i), h = hash(float2(k, 3.1)), h2 = hash(float2(k, 9.4));
            float life = fract(sky.frame.z * (0.045 + 0.05 * h) + h2);
            float angle = (done - life * (0.05 + 0.10 * h)) * 6.2831853;
            float out = sky.ring.z + (h2 - 0.42) * 0.060 * life + 0.030 * sky.ringLook.z * life;
            float d = length(p - out * float2(sin(angle), cos(angle)));
            sum += tint * exp(-d * d / 0.0000085) * (1 - life) * smoothstep(0.0, 0.12, life) * 0.9 * step(0.004, done);
        }
        return sum * sky.ringLook.x;
    }

    // Finish --------------------------------------------------------------------------------------

    static float3 film(float3 x) {
        // A soft shoulder that keeps bright color from turning white.
        float3 y = x * (2.51 * x + 0.03) / (x * (2.43 * x + 0.59) + 0.14);
        float gray = dot(y, float3(0.2126, 0.7152, 0.0722));
        return saturate(mix(float3(gray), y, 1.06));
    }

    fragment float4 scene(Point in [[stage_in]], constant Sky &sky [[buffer(0)]], texture2d<float> shape [[texture(0)]], texture2d<float> detail [[texture(1)]], texture2d<float> land [[texture(2)]]) {
        constexpr sampler tap(filter::linear, address::clamp_to_edge);
        float2 uv = in.uv;
        int octaves = sky.camera.w > 1.5 ? 6 : sky.camera.w > 0.5 ? 5 : 4;
        float4 here = shape.sample(tap, float2(uv.x, 1 - uv.y));
        // Near things move a little more than far ones when the phone tilts.
        float covered = land.sample(tap, float2(uv.x, 1 - uv.y)).r;
        float depth = covered > 0.5 ? saturate(2.2 * covered / here.w) : uv.y < sky.camera.z ? 0.9 : 0.15;
        uv += sky.camera.xy * (0.15 + 0.85 * depth);

        float3 color = 0;
        covered = land.sample(tap, float2(uv.x, 1 - uv.y)).r;
        bool isWater = uv.y < sky.camera.z - 0.0004;
        if (!isWater || covered > 0.005) color = above(uv, shape, detail, land, tap, sky, octaves, false);
        if (!isWater) {
            // Light falling through the gaps in the hills.
            if (sky.place.z > 0.02 && sky.camera.w > 0.5) {
                float2 source = float2(sky.place.x, sky.camera.z + sky.place.y), step = (source - uv) / 14.0;
                float seen = 0, weight = 1, total = 0; float2 at = uv + step * hash(in.position.xy);
                for (int i = 0; i < 14; i++) {
                    seen += (1 - land.sample(tap, float2(at.x, 1 - at.y)).r) * weight;
                    total += weight; weight *= 0.93; at += step;
                }
                float d = length(across(uv, sky));
                color += sky.light.rgb * sky.place.z * pow(seen / total, 1.6) * exp(-d * 3.4) * 0.20;
            }
        }
        if (isWater && covered < 0.995) {
            float3 bank0 = color;
            float3 way = ray(uv, sky);
            float distance = min(34.0, eye / max(0.0005, -way.y));
            float2 p = float2(way.x, way.z) * distance;
            float t = sky.frame.z;
            // Long slow swells with small ripples on top. Distance flattens both.
            float calm = 1 / (1 + distance * 0.42);
            float3 w1 = slopedNoise(p * float2(1.6, 3.6) + float2(t * 0.10, t * 0.16));
            float3 w2 = slopedNoise(turn * p * float2(5.2, 9.5) + float2(-t * 0.17, t * 0.24));
            float3 w3 = slopedNoise(turn * p * float2(15.0, 26.0) + float2(t * 0.30, -t * 0.22));
            float2 slope = w1.yz * 0.020 + w2.yz * 0.013 + w3.yz * 0.007 * calm;
            float gust = smoothstep(0.35, 0.75, fbm(p * float2(0.45, 1.1) + t * 0.018, 3));
            slope *= 0.45 + 0.95 * gust;
            float2 mirror = float2(uv.x + slope.x * 0.55 * (0.25 + calm), 2 * sky.camera.z - uv.y + 0.0015 + slope.y * 0.62 * (0.22 + calm));
            mirror = clamp(mirror, float2(0.001, sky.camera.z + 0.0006), float2(0.999, 0.999));
            float3 back = above(mirror, shape, detail, land, tap, sky, max(3, octaves - 2), true) + halo(mirror, sky) * 0.60;
            float facing = saturate(-way.y / length(way) + slope.y * 0.9);
            float fresnel = 0.035 + 0.965 * pow(1 - facing, 5.0);
            float3 deep = mix(sky.zenith.rgb, sky.middle.rgb, 0.22) * 0.20 + sky.light.rgb * 0.004;
            color = mix(deep, back * 0.94, saturate(fresnel * 0.86 + 0.12));
            // Sparkle on the path under the light.
            float under = exp(-pow((uv.x - sky.place.x + slope.x * 1.6) * (9.0 - 4.5 * saturate((sky.camera.z - uv.y) * 2.2)), 2.0));
            float2 fine = p * float2(88.0, 190.0);
            float spark = noise(fine + float2(t * 0.9, -t * 0.7)) * noise(turn * fine * 0.61 + float2(-t * 0.6, t * 0.8));
            float glint = smoothstep(0.46, 0.78, spark) * under * smoothstep(-0.06, 0.06, sky.place.y) * (0.35 + 0.65 * gust);
            color += sky.light.rgb * glint * 0.95 * smoothstep(0.0, 0.05, sky.camera.z - uv.y) * smoothstep(0.30, 0.95, distance) * (1 - smoothstep(5.0, 11.0, distance));
            // Mist close to the far shore.
            float3 veil = mix(sky.haze.rgb, air(float2(uv.x, sky.camera.z + 0.02), sky), 0.42);
            float bank = sky.direction.w * (1 - exp(-distance * 0.115)) * (0.45 + 0.85 * fbm(float2(uv.x * 4.0 + t * 0.012, distance * 0.35), 3));
            color = mix(color, veil, saturate(bank * 0.75));
            color = mix(color, bank0, covered);
        }
        color += halo(uv, sky);

        color = film(color * sky.zenith.w * 1.22);
        float2 v = uv - float2(0.5, 0.55);
        color *= 1 - 0.20 * smoothstep(0.30, 0.95, dot(v, v) * 2.4);
        color = pow(color, float3(1 / 2.2));
        // Fine grain hides banding in slow gradients.
        float grain = hash(in.position.xy + fract(sky.frame.z) * 61.0) + hash(in.position.yx * 1.31 + 7.0) - 1.0;
        color += grain * (1.4 / 255.0) * sky.cloudShade.w;
        return float4(color, 1);
    }
    """
}
