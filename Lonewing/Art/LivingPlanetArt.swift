import CoreGraphics

/// The shaders of the scene LIVING PLANET (see `LivingPlanetItem`). The pictures are in Assets/Images/Scenes.
/// The sprites of the planet, its light and its ring are measured in radii of the planet.
enum LivingPlanetArt {
    /// The planet: a sphere that is calculated for each pixel from two flat pictures (longitude, latitude).
    /// `u_texture` is the surface. `u_lights` has red = veins and dots, green = lakes, blue = clouds.
    /// `u_axis1...3` are the axes of the planet on the screen (it turns with them). `u_ship` and `u_sun` are the
    /// directions of the ship and the sun as the planet sees them. `u_wind` is (cos, sin) of the turn of the clouds.
    /// `u_time` values: `u_life` is (time, awake 0...1, lights 0...1, stolen energy 0...1), `u_beat` is (light of the
    /// heartbeat, seconds since it, rest of the light, mist of the forest), `u_tilt` is (cos, sin, depth) of the ring.
    static let planetShader = """
    vec2 planetPlace(vec3 p) {
        return vec2(atan(p.x, p.z) / 6.2831853 + 0.5, asin(clamp(p.y, -1.0, 1.0)) / 3.1415927 + 0.5);
    }
    vec3 planetCloud(float t) {
        float x = clamp(t, 0.0, 1.0) * 3.0;
        vec3 a = vec3(0.086, 0.133, 0.180);
        vec3 b = vec3(0.227, 0.361, 0.376);
        vec3 c = vec3(0.588, 0.722, 0.627);
        vec3 d = vec3(0.957, 0.965, 0.847);
        if (x < 1.0) { return mix(a, b, x); }
        if (x < 2.0) { return mix(b, c, x - 1.0); }
        return mix(c, d, x - 2.0);
    }
    void main() {
        vec2 q = (v_tex_coord - 0.5) * 2.06;
        float r = length(q);
        float cover = clamp((1.0 - r) * 330.0 + 0.5, 0.0, 1.0);
        if (cover <= 0.0) {
            gl_FragColor = vec4(0.0);
        } else {
        float r2 = min(r * r, 0.9995);
        vec3 n = normalize(vec3(q, sqrt(1.0 - r2)));
        vec3 p = vec3(dot(n, u_axis1), dot(n, u_axis2), dot(n, u_axis3));
        float time = u_life.x;
        float awake = u_life.y;
        float ca = clamp(dot(p, u_ship), -1.0, 1.0);
        float an = acos(ca);
        vec3 tg = (u_ship - ca * p) / max(sin(an), 0.12);

        // The surface creeps to the ship: two pictures that fade into each other, so it never jumps.
        float creep = (0.018 * awake + 0.012 * u_life.z) * 2.6 * clamp(an / 0.3, 0.0, 1.0) * exp(-0.5 * an);
        float f1 = fract(time / 4.2);
        float f2 = fract(time / 4.2 + 0.5);
        vec3 p1 = normalize(p - tg * creep * (f1 - 0.5));
        vec3 p2 = normalize(p - tg * creep * (f2 - 0.5));
        vec3 color = texture2D(u_texture, planetPlace(p1)).rgb * (1.0 - abs(2.0 * f1 - 1.0))
                   + texture2D(u_texture, planetPlace(p2)).rgb * (1.0 - abs(2.0 * f2 - 1.0));
        float tone = dot(color, vec3(0.3333));
        float nl = dot(u_sun, p);
        vec3 toSun = normalize(u_sun - nl * p + vec3(0.0001));
        float higher = dot(texture2D(u_texture, planetPlace(normalize(p + toSun * 0.008))).rgb, vec3(0.3333));
        float bump = clamp((tone - higher) * 1.1, -0.4, 0.4);

        // Waves in the growth go to the ship, against the clouds.
        float wob = (tone - 0.5) * 2.2;
        float phase = an * 17.0 + time * 2.1 + wob;
        float reach = exp(-0.55 * an) * awake;
        float wave = sin(phase) * reach;
        float slope = -dot(u_sun, tg) * cos(phase) * 0.16 * reach;
        vec3 light = texture2D(u_lights, planetPlace(p)).rgb;
        float dry = 1.0 - 0.80 * light.g;
        float day = smoothstep(-0.22, 0.85, nl + bump * 0.8 + slope * 0.6);
        float lum = 0.36 + 0.76 * day + 0.10 * wave * (0.4 + day) + bump * 0.10;
        color *= lum * mix(vec3(0.90, 1.0, 0.96), vec3(1.04, 1.03, 0.98), day);

        // The clouds turn the other way, with a soft shadow.
        vec3 axis = vec3(0.0995, 0.99504, 0.0);
        vec3 pc = p * u_wind.x + cross(axis, p) * u_wind.y + axis * dot(axis, p) * (1.0 - u_wind.x);
        vec3 ps = normalize(p + 0.03 * u_sun);
        ps = ps * u_wind.x + cross(axis, ps) * u_wind.y + axis * dot(axis, ps) * (1.0 - u_wind.x);
        float cloud = texture2D(u_lights, planetPlace(pc)).b;
        float shade = texture2D(u_lights, planetPlace(ps)).b;
        color *= 1.0 - 0.20 * shade * day;
        color = mix(color, planetCloud(0.10 + 0.92 * day), 0.42 * min(cloud * 1.15, 1.0) * dry);

        // The lights in the veins: strongest below the ship. At each heartbeat a ring of light runs to that point.
        float night = 1.0 - 0.62 * day;
        float beat = u_beat.x;
        float age = u_beat.y;
        float w = (an - (1.75 - age)) / 0.13;
        float ring = exp(-w * w) * smoothstep(0.0, 0.25, age) * (1.0 - smoothstep(1.35, 1.8, age));
        float s1 = an / 0.55;
        float s2 = an / 0.2;
        float spot = exp(-s1 * s1) * (0.55 + 0.85 * beat) + 0.6 * exp(-s2 * s2);
        float rest = (0.05 + 0.13 * awake * (0.6 + 0.4 * sin(time * 0.7 + wob * 2.0))) * awake;
        float glow = (u_life.z * (spot * 1.1 + 0.75 * ring) + 0.35 * awake * ring * (1.0 - u_life.z) + rest) * u_beat.z;
        glow += u_life.w * exp(-1.1 * an) * 0.75 * (0.6 + 0.4 * sin(an * 13.0 - time * 6.0));
        float veins = light.r * 1.95 * dry * (1.0 - 0.5 * cloud) * glow;
        color += veins * night * 0.95 * vec3(0.588, 1.0, 0.588);
        color += clamp(veins - 0.55, 0.0, 1.0) * night * 0.6 * vec3(0.922, 1.0, 0.843);
        color += glow * night * 0.20 * min(tone * 1.6, 1.0) * dry * vec3(0.588, 1.0, 0.588);

        // The ring throws a soft shadow.
        vec2 t = q + vec2(0.0, 0.08);
        vec2 u = vec2(t.x * u_tilt.x - t.y * u_tilt.y, (-t.x * u_tilt.y - t.y * u_tilt.x) / u_tilt.z);
        float band = (length(u) - 1.42) / 1.2;
        color *= 1.0 - 0.22 * smoothstep(-0.02, 0.2, band) * (1.0 - smoothstep(0.7, 1.0, band)) * step(0.0, u.y);

        // Air: soft light at the edge.
        float rim = pow(1.0 - n.z, 2.6) * (0.22 + 0.60 * smoothstep(-0.45, 0.6, nl));
        float edge = (1.0 - sqrt(r2)) * 100.0;
        rim += 0.55 * exp(-edge * edge) * (0.5 + 0.5 * smoothstep(-0.6, 0.5, nl));
        color += rim * 0.80 * vec3(0.667, 0.910, 0.647);
        color = mix(color, vec3(0.227, 0.274, 0.274), 0.24 * u_beat.w);
        gl_FragColor = vec4(clamp(color, 0.0, 1.0) * cover, cover) * v_color_mix.a;
        }
    }
    """

    /// The green light around the planet. Additive. `u_glow` is (half of the size in radii, x and y of the sun).
    static let haloShader = """
    void main() {
        vec2 q = (v_tex_coord - 0.5) * 2.0 * u_glow.x;
        float r = length(q);
        float out1 = max(r - 1.0, 0.0) * 110.0;
        float sun = clamp(dot(q, u_glow.yz) / max(r, 0.01), 0.0, 1.0);
        float a = exp(-out1 / 7.0) * (0.34 + 0.40 * sun) + exp(-out1 / 48.0) * 0.226;
        a *= 1.0 - smoothstep(u_glow.x * 0.72, u_glow.x, r);
        gl_FragColor = vec4(vec3(0.339, 0.621, 0.367) * a * v_color_mix.a, 1.0);
    }
    """

    /// The ring. The picture has the ring as a band: across = around the ring, down = from the inside to the outside.
    /// Its upper half is sharp, its lower half is softer, for the narrow ends. `u_band` is (half of the width and height
    /// of the sprite in radii, depth of the ring, how far it has turned 0...1), `u_part` is 0 for the whole ring behind
    /// the planet and 1 for the part in front of it.
    static let ringShader = """
    void main() {
        vec2 q = vec2((v_tex_coord.x - 0.5) * 2.0 * u_band.x, (0.5 - v_tex_coord.y) * 2.0 * u_band.y);
        vec2 p = vec2(q.x, q.y / u_band.z);
        float row = (length(p) - 1.42) / 1.2;
        if (row <= 0.0 || row >= 1.0) {
            gl_FragColor = vec4(0.0);
        } else {
        float an = atan(p.y, p.x);
        float across = fract(an / 6.2831853 - u_band.w);
        vec4 sharp = texture2D(u_texture, vec2(across, 1.0 - (1.5 + row * 253.0) / 512.0));
        vec4 soft = texture2D(u_texture, vec2(across, 1.0 - (257.5 + row * 253.0) / 512.0));
        vec4 c = mix(sharp, soft, abs(sin(an)));
        float s = (an + 2.234) / 0.34;
        c.rgb *= (0.80 + 0.28 * cos(an + 0.6)) * (1.0 - 0.55 * exp(-s * s));
        float disc = clamp((1.0 - length(q)) * 330.0 + 0.5, 0.0, 1.0) * smoothstep(-0.004, 0.004, q.y);
        vec4 whole = vec4(c.rgb * 0.92, c.a * 0.78) * (1.0 - disc);
        vec4 front = vec4(c.rgb * 0.855, c.a * 0.72) * disc;
        gl_FragColor = mix(whole, front, u_part) * v_color_mix.a;
        }
    }
    """

    /// One strip of the dark, wet ground. It repeats, and the light of the planet falls on it. `u_strip` is (first row
    /// and number of rows in the picture, how far it has moved 0...1, its top under the horizon), `u_lit` is (width of
    /// the sprite, x of the planet, light 0...1), `u_ends` is where the strip starts and ends.
    static let groundShader = """
    void main() {
        float x = (v_tex_coord.x - 0.5) * u_lit.x;
        float down = (1.0 - v_tex_coord.y) * u_strip.y;
        vec2 place = vec2((1.0 + fract(x / 658.375 + u_strip.z) * 1145.0) / 1147.0, 1.0 - (u_strip.x + down) / 442.0);
        vec4 c = texture2D(u_texture, place);
        float deep = clamp((down * 0.575 + u_strip.w) / 91.0, 0.0, 1.0);
        float w = (x - u_lit.y) / (95.0 + 90.0 * deep);
        float lit = exp(-w * w) * u_lit.z * (1.0 - 0.45 * deep);
        c.rgb += lit * (pow(c.g * 3.64, 1.3) * 0.55 + 0.05) * c.a * 0.60 * vec3(0.588, 1.0, 0.588);
        c *= smoothstep(u_ends.x - 25.0, u_ends.x + 25.0, x) * (1.0 - smoothstep(u_ends.y - 25.0, u_ends.y + 25.0, x));
        gl_FragColor = c * v_color_mix.a;
    }
    """
}
