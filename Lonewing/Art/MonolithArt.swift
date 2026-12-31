import CoreGraphics

/// The shaders of the scene MONOLITH (see `MonolithItem`). The pictures are in Assets/Images/Scenes.
/// All lengths are in units of the scene (1/390 of the scene height).
enum MonolithArt {
    /// The plain seen from low above it: rows near the horizon are far away and move slowly.
    /// The picture monolithPlain.png repeats. It has no colors: red is the fine sand, green and blue are softer copies of
    /// it for the rows that are far away. `u_plain` is (width, height, height of the haze over the horizon, foot of the
    /// monolith under the horizon), `u_move` is (how far the plain moved, the x of the monolith, the light 0...1).
    static let plainShader = """
    vec3 monolithSand(float t) {
        float x = clamp(t, 0.0, 1.0) * 3.0;
        vec3 a = vec3(0.2275, 0.2275, 0.1961);
        vec3 b = vec3(0.4392, 0.4157, 0.3216);
        vec3 c = vec3(0.6980, 0.6118, 0.4392);
        vec3 d = vec3(0.9412, 0.8392, 0.6353);
        if (x < 1.0) { return mix(a, b, x); }
        if (x < 2.0) { return mix(b, c, x - 1.0); }
        return mix(c, d, x - 2.0);
    }
    void main() {
        float x = (v_tex_coord.x - 0.5) * u_plain.x;
        float y = (1.0 - v_tex_coord.y) * u_plain.y - u_plain.z;
        float foot = u_plain.w;
        float light = u_move.z;
        float row = max(y, 0.25);
        float scale = row / foot;
        vec2 place = vec2((x / scale) * 1.9 / 2048.0 + u_move.x, foot / row * 900.0 / 1024.0);
        vec3 grain = texture2D(u_texture, fract(place)).rgb - 0.5;
        float soft = smoothstep(0.35, 0.95, scale);
        float softer = smoothstep(0.08, 0.35, scale);
        float g = mix(grain.b, mix(grain.g, grain.r, soft), softer);
        float dx = x - u_move.y;
        float nearby = exp(-(dx / 300.0) * (dx / 300.0));
        float tone = 0.50 + g * 1.25 - 0.17 * smoothstep(12.0, 75.0, row) + 0.20 * exp(-row / 7.0) * (0.45 + 0.75 * nearby);
        vec3 sand = monolithSand(tone);
        float wide = 26.0 + row * 2.6;
        float pool = exp(-(dx / wide) * (dx / wide)) * exp(-max(row - foot, 0.0) / 46.0) * smoothstep(1.0, foot, row);
        pool += 0.45 * exp(-abs(dx) / 150.0) * exp(-abs(row - foot) / 22.0);
        sand += pool * light * (sand * vec3(1.15, 0.22, 0.05) + vec3(0.2275, 0.0549, 0.0314));
        float haze = 0.30 * exp(-((y - 2.0) / 11.0) * ((y - 2.0) / 11.0));
        float ground = clamp(y / 1.5, 0.0, 1.0);
        vec3 c = min(sand, vec3(1.0)) * ground * (1.0 - haze) + vec3(0.698, 0.659, 0.502) * haze;
        float a = ground * (1.0 - haze) + haze;
        gl_FragColor = vec4(c, a) * v_color_mix.a;
    }
    """

    /// The face of the monolith with the red light of the flare on it. `u_face` is (width, height, x and y of the flare
    /// from the center, y down), `u_glow` is the light 0...1.
    static let faceShader = """
    void main() {
        vec4 t = texture2D(u_texture, v_tex_coord);
        vec2 p = vec2((v_tex_coord.x - 0.5) * u_face.x, (0.5 - v_tex_coord.y) * u_face.y) - u_face.zw;
        float w = exp(-sqrt(p.y * p.y + p.x * p.x * 2.25 + 60.0) / 44.0) + 0.16;
        vec3 c = t.rgb + w * u_glow * (t.rgb * vec3(0.95, -0.05, -0.30) + t.a * vec3(0.3216, 0.0471, 0.0235));
        gl_FragColor = vec4(clamp(c, vec3(0.0), vec3(t.a)), t.a) * v_color_mix.a;
    }
    """

    /// The red light in the space around the monolith (added to the sky). `u_size` is (width, height).
    static let haloShader = """
    void main() {
        vec2 p = (v_tex_coord - 0.5) * u_size;
        float edge = 1.0 - smoothstep(0.75, 1.0, length(p) / (0.5 * u_size.x));
        float light = exp(-sqrt(dot(p, p) + 400.0) / 70.0) * 0.55 * 0.55 * u_glow * edge;
        gl_FragColor = vec4(vec3(1.0, 0.2588, 0.1725) * light * v_color_mix.a, 1.0);
    }
    """

    /// The flare (added to the picture): a white core, a red glow, a line of light up and down, and a long, thin line to
    /// the sides. `u_size` is (width, height), `u_offset` the y of the flare from the center (y down). `u_flare` is
    /// (first spark 0...1, how far the flare has grown 0...1, pulse 0...1).
    static let flareShader = """
    void main() {
        float x = (v_tex_coord.x - 0.5) * u_size.x;
        float y = (0.5 - v_tex_coord.y) * u_size.y - u_offset;
        float spark = u_flare.x;
        float grown = u_flare.y;
        float pulse = u_flare.z;
        float light = grown * pulse;
        float bright = 0.35 * spark * (1.0 - grown) + light;
        vec3 red = vec3(1.0, 0.2588, 0.1725);
        float cx = x / (1.2 + 2.1 * bright);
        float cy = y / (1.4 + 3.8 * bright);
        vec3 c = vec3(1.0, 0.941, 0.882) * 1.15 * exp(-cx * cx - cy * cy) * min(1.0, spark * 1.3 + grown);
        c += red * 1.05 * exp(-sqrt(x * x + 0.81 * y * y) / (2.2 + 7.5 * bright)) * (0.45 * spark + 0.75 * light);
        float up = pow(clamp(1.0 + y / (8.0 + 82.0 * grown), 0.0, 1.0), 1.5) * 0.55;
        float down = pow(clamp(1.0 - y / (8.0 + 134.0 * grown), 0.0, 1.0), 1.3);
        float beam = (y < 0.0 ? up : down) * smoothstep(0.0, 0.02, grown);
        float thin = x / (0.55 + 0.45 * clamp(1.0 - abs(y) / 60.0, 0.0, 1.0));
        c += vec3(1.0, 0.745, 0.588) * exp(-thin * thin) * beam * (0.25 + 0.75 * pulse) * grown;
        c += red * exp(-abs(x) / (2.2 + 2.5 * pulse)) * beam * light * 0.55;
        float side = clamp(1.0 - abs(x) / ((60.0 + 230.0 * pulse) * grown + 1.0), 0.0, 1.0);
        c += vec3(1.0, 0.2588, 0.207) * exp(-(y / 0.62) * (y / 0.62)) * side * side * light * 0.75;
        c += red * exp(-(y / 2.6) * (y / 2.6)) * pow(side, 2.4) * light * 0.16;
        gl_FragColor = vec4(min(c, vec3(1.0)) * v_color_mix.a, 1.0);
    }
    """
}
