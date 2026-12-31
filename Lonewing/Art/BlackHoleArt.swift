import CoreGraphics

/// The shader of the final scene BLACK HOLE (see `BlackHoleItem`). The pictures are in Assets/Images/Scenes.
enum BlackHoleArt {
    /// The whole picture of the hole. For each pixel it follows the light back past the hole, in small steps (u is
    /// 1 / distance, u'' = 1.5 u^2 - u). So the stars, the gas disc and the two gas curtains bend as at a real black
    /// hole. All distances are in radii of the hole (its horizon is at 1). The last value of each `vec4 c` is how much
    /// the gas covers.
    /// `u_texture` is the disc: across = angle, down = square root of the distance; red = light, green = how dense,
    /// blue = soft light. `u_gas` has the curtains (red, green) and the sky (blue). `u_colors` has three rows: the colors
    /// of the disc, the curtains and the sky.
    /// `u_view` is (width, height, x and y of the hole from the middle) in units, `u_eye` is (distance, sin and cos of the
    /// height over the disc, turn of the sky), `u_roll` is (cos, sin of the tilt, light of the scene 1...0), `u_clock` is
    /// (time, light of the gas, contrast of the disc, size of a pixel), `u_gasTurn` has the directions of the curtains.
    static let shader = """
    vec3 holeColor(texture2d<float> colors, float row, float t) {
        return texture2D(colors, vec2((0.5 + clamp(t, 0.0, 1.0) * 255.0) / 256.0, 1.0 - (row + 0.5) / 3.0)).rgb;
    }
    vec4 holeDisc(texture2d<float> disc, texture2d<float> colors, vec4 clock, float r, vec3 p, vec3 dir) {
        if (r < 2.5 || r > 34.0) { return vec4(0.0); }
        float row = (sqrt(r) - 1.5811) / 4.2499;
        float turn = atan(p.x, p.z) / 6.2831853;
        float spin = 0.36606 / (r * sqrt(r));
        float a = clock.x / 9.0;
        float w1 = fract(a);
        float w2 = fract(a + 0.5);
        float y = 1.0 - (0.5 + row * 511.0) / 512.0;
        vec3 t1 = texture2D(disc, vec2((4.0 + fract(turn - spin * (w1 - 0.5) * 9.0) * 2040.0) / 2048.0, y)).rgb;
        vec3 t2 = texture2D(disc, vec2((4.0 + fract(turn - spin * (w2 - 0.5) * 9.0 + 0.37) * 2040.0) / 2048.0, y)).rgb;
        vec3 t = mix(t2, t1, 1.0 - abs(2.0 * w1 - 1.0));
        float flat_ = clamp(abs(dir.y) * 14.0 * clock.z, 0.0, 1.0);
        float tone = (mix(t.b, t.r, flat_) - 0.5) * 1.35;
        float side = 0.5 + 0.5 * (p.x * dir.z - p.z * dir.x) / r;
        float hot = exp(-(r - 3.0) / 3.6);
        float light = 0.13 + 0.50 * hot + 0.33 * exp(-r / 13.0) + 0.52 * tone * (1.0 - 0.45 * hot);
        light *= 0.80 + 0.30 * side;
        float dense = min(t.g * 1.05, 0.97);
        return vec4(holeColor(colors, 0.0, light) * (1.0 + 0.42 * hot * (0.4 + side)) * clock.y * dense, dense);
    }
    vec4 holeGas(texture2d<float> gas, texture2d<float> colors, vec4 clock, float r, float high, float index, float tall, float dense) {
        float around = sqrt(max(r * r - high * high, 0.01));
        float up = high / (tall * pow(around, 1.05));
        float along = (log(around) - 1.0986) / 2.3671;
        if (up <= 0.0 || up >= 1.0 || along <= 0.0 || along >= 1.0) { return vec4(0.0); }
        float a = clock.x / 11.0 + index * 0.31;
        float w1 = fract(a);
        float w2 = fract(a + 0.5);
        float y = 1.0 - (index * 512.0 + 1.0 + up * 510.0) / 1024.0;
        vec2 t1 = texture2D(gas, vec2(along + (w1 - 0.5) * 0.11, y)).rg;
        vec2 t2 = texture2D(gas, vec2(along + (w2 - 0.5) * 0.11, y)).rg;
        vec2 t = mix(t2, t1, 1.0 - abs(2.0 * w1 - 1.0));
        float light = (0.24 + 0.62 / (1.0 + pow(around / 9.0, 1.6))) * (1.12 - 0.40 * up);
        float cover = min(t.g * dense * 1.05, 0.94) * min(1.0, around / 3.5);
        return vec4(holeColor(colors, 1.0, 0.12 + light * 0.70 + (t.r - 0.5) * 0.62) * cover, cover * 0.9);
    }
    float holeStars(vec2 place) {
        vec2 grid = place * vec2(180.0, 90.0);
        vec2 cell = floor(grid);
        vec3 h = fract(vec3(cell.x * 0.1031, cell.y * 0.1130, cell.x * 0.0973 + cell.y * 0.0871) + 0.137);
        h += dot(h, h.yzx + 33.33);
        h = fract((h.xxy + h.yzz) * h.zyx);
        vec2 q = (grid - cell - 0.12 - 0.76 * h.xy) * vec2(max(sin(place.y * 3.14159), 0.1), 1.0);
        float size = 0.022 + 0.035 * h.z * h.z * h.z * h.z;
        return (0.25 + 0.75 * h.z * h.z * h.z * h.z) * exp(-dot(q, q) / (size * size)) * step(0.30, h.y);
    }
    void main() {
        vec2 at = (v_tex_coord - 0.5) * u_view.xy - u_view.zw;
        float far = u_eye.x;
        vec2 tilted = vec2(at.x * u_roll.x - at.y * u_roll.y, at.x * u_roll.y + at.y * u_roll.x);
        vec3 d = normalize(vec3(tilted, -400.0));
        d = vec3(d.x, d.y * u_eye.z + d.z * u_eye.y, -d.y * u_eye.y + d.z * u_eye.z);
        vec3 e1 = vec3(0.0, u_eye.y, u_eye.z);
        float c = -dot(d, e1);
        vec3 e2 = d + c * e1;
        float s = max(length(e2), 0.0001);
        e2 /= s;
        vec4 goal;
        goal.x = atan(e1.y, -e2.y);
        goal.y = goal.x + 3.1415927;
        vec2 n1 = vec2(cos(u_gasTurn.x), sin(u_gasTurn.x));
        vec2 n2 = vec2(cos(u_gasTurn.y), sin(u_gasTurn.y));
        goal.z = atan(e1.x * n1.x - e1.z * n1.y, -(e2.x * n1.x - e2.z * n1.y));
        goal.w = atan(e1.x * n2.x - e1.z * n2.y, -(e2.x * n2.x - e2.z * n2.y));
        goal.zw += 3.1415927 * step(goal.zw, vec2(0.0));
        vec3 p3 = cos(goal.z) * e1 + sin(goal.z) * e2;
        vec3 p4 = cos(goal.w) * e1 + sin(goal.w) * e2;
        if (p3.x * n1.y + p3.z * n1.x < 0.0) { goal.z += 3.1415927; p3 = -p3; }
        if (p4.x * n2.y + p4.z * n2.x < 0.0) { goal.w += 3.1415927; p4 = -p4; }
        float u = 1.0 / far;
        float v = c / (far * s);
        float a = 0.0;
        float angle = 0.0;
        float isFree = 0.0;
        vec4 found = vec4(0.0);
        const float h = 0.105;
        for (int i = 0; i < 80; i++) {
            a = u * (1.5 * u - 1.0);
            vec4 x = goal - angle;
            found += step(vec4(0.0), x) * step(x, vec4(h * 0.99999)) * (u + v * x + 0.5 * a * x * x);
            float next = u + v * h + 0.5 * a * h * h;
            if (next <= 0.0) {
                angle += h * u / (u - next);
                isFree = 1.0;
                break;
            }
            v += 0.5 * h * (a + next * (1.5 * next - 1.0));
            u = next;
            angle += h;
            if (u > 0.6667 && v > 0.0) { break; }
        }
        vec4 r = 1.0 / max(found, vec4(0.0001));
        vec4 c1 = holeDisc(u_texture, u_colors, u_clock, r.x, r.x * (cos(goal.x) * e1 + sin(goal.x) * e2), d);
        vec4 c2 = holeDisc(u_texture, u_colors, u_clock, r.y, r.y * (cos(goal.y) * e1 + sin(goal.y) * e2), d);
        vec4 c3 = holeGas(u_gas, u_colors, u_clock, r.z, r.z * p3.y, 0.0, 1.12, 1.0);
        vec4 c4 = holeGas(u_gas, u_colors, u_clock, r.w, r.w * p4.y, 1.0, 0.85, 0.9);
        vec4 o = 1.0 - vec4(c1.a, c2.a, c3.a, c4.a);
        vec3 color = c1.rgb * mix(1.0, o.z, step(goal.z, goal.x)) * mix(1.0, o.w, step(goal.w, goal.x));
        color += c2.rgb * o.x * mix(1.0, o.z, step(goal.z, goal.y)) * mix(1.0, o.w, step(goal.w, goal.y));
        color += c3.rgb * mix(1.0, o.x, step(goal.x, goal.z)) * mix(1.0, o.y, step(goal.y, goal.z)) * mix(1.0, o.w, step(goal.w, goal.z));
        color += c4.rgb * mix(1.0, o.x, step(goal.x, goal.w)) * mix(1.0, o.y, step(goal.y, goal.w)) * mix(1.0, o.z, step(goal.z, goal.w));
        float open = o.x * o.y * o.z * o.w;
        float b = far * s / sqrt(max(1.0 - s * s / far, 0.02));
        float pixel = far * u_clock.w;
        float rim = smoothstep(2.598, 2.598 + 1.5 * pixel, b);
        if (isFree > 0.5) {
            vec3 out_ = cos(angle) * e1 + sin(angle) * e2;
            vec2 sky = vec2(fract((atan(out_.x, -out_.z) + u_eye.w) / 6.2831853 + 0.5), acos(clamp(out_.y, -1.0, 1.0)) / 3.1415927);
            float tone = texture2D(u_gas, vec2((4.0 + sky.x * 1016.0) / 1024.0, 1.0 - (1.0 + sky.y * 510.0) / 1024.0)).b / 1.6;
            color += open * rim * (holeColor(u_colors, 2.0, tone) * u_clock.y + holeStars(sky) * vec3(1.0, 0.92, 0.80));
        }
        float line = (b - 2.62) / (0.012 + 0.9 * pixel);
        color += vec3(0.98, 0.74, 0.56) * exp(-line * line) * (0.012 / (0.012 + 0.5 * pixel)) * 0.6 * (1.0 - c1.a * step(goal.x, 3.1415927)) * u_clock.y;
        float around = b / 2.6;
        float side = tilted.x / (400.0 * 2.6 / far);
        float low = tilted.y / (400.0 * 2.6 / far) + 0.3;
        vec3 glow = vec3(1.0, 0.62, 0.36) * (0.20 * exp(-abs(around - 1.5) * 1.3) + 0.10 * exp(-around * 0.30));
        glow += vec3(1.0, 0.70, 0.46) * 0.13 * exp(-abs(low) * 1.6 - abs(side) * 0.45);
        color += glow * u_clock.y * (0.10 + 0.90 * smoothstep(0.8, 1.25, around));
        vec3 over = max(color - 0.68, 0.0);
        color = min(color, 0.68) + 0.32 * (1.0 - exp(-over / 0.32));
        float grey = dot(color, vec3(0.3333));
        color = max(color * vec3(1.05, 1.0, 0.95) - grey * vec3(0.03, 0.03, 0.02), 0.0);
        vec2 edge = v_tex_coord - 0.5;
        color *= 1.0 - 0.34 * clamp(edge.x * edge.x * 2.2 + edge.y * edge.y * 1.8, 0.0, 1.0);
        gl_FragColor = vec4(color * u_roll.z * v_color_mix.a, v_color_mix.a);
    }
    """
}
