// The center is always the unmodified terminal texture. Draw only in padding.
void mainImage(out vec4 color, in vec2 p) {
    vec2 size = iResolution.xy;
    color = texture(iChannel0, p / size);
    vec2 edge = min(p, size - p);
    if (min(edge.x, edge.y) > 12.0 || size.x < 160.0 || size.y < 72.0) return;

    vec3 ice = vec3(0.47, 0.90, 1.0);
    vec3 violet = vec3(0.77, 0.56, 1.0);
    vec2 d = floor(edge) - 6.0;
    if ((d.x == 0.0 && d.y >= 0.0 && d.y < 13.0) ||
        (d.y == 0.0 && d.x >= 0.0 && d.x < 17.0)) {
        color.rgb = mix(color.rgb, ice, 0.88);
    }
    float x = abs(floor(p.x) - floor(size.x * 0.5));
    if (x > 50.0) return;
    float y = floor(edge.y) - 6.0;
    if (p.y > size.y * 0.5) {
        if (x > 21.0 && y == 0.0) color.rgb = mix(color.rgb, violet, 0.44);
        if (x <= 18.0 && mod(x, 4.0) < 2.0) {
            float h = x < 2.0 ? 4.0 : x < 6.0 ? 2.0 : x < 10.0 ? 3.0 : x < 14.0 ? 1.0 : 0.0;
            if (abs(y) <= h) color.rgb = x < 6.0 ? ice : violet;
        }
    } else if (y == 0.0 && (x < 10.0 || (x >= 14.0 && x < 19.0))) {
        color.rgb = mix(color.rgb, x < 10.0 ? violet : ice, 0.72);
    }
}
