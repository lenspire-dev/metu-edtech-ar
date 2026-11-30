shader_type spatial;
render_mode unshaded, cull_disabled;
// Kamera goruntusunu formatina gore gosterir (Godot'nun Android kamera ornegindeki donusum).
// mode 0: RGB   mode 1: YCbCr ayri duzlem (Y + CbCr)   mode 2: YCbCr ic ice (YUYV)
// color_range 0: tam aralik (0-255)   1: video araligi (16-235/240, Android'de cogunlukla bu)
uniform sampler2D rgb_texture : filter_linear;
uniform sampler2D y_texture : filter_linear;
uniform sampler2D cbcr_texture : filter_linear;
uniform sampler2D ycbcr_texture : filter_nearest;
uniform int mode = 0;
uniform int color_range = 0;

vec3 normalize_ycbcr(float y, vec2 cbcr) {
	vec3 r;
	if (color_range == 1) {
		r.r = (y - 16.0 / 255.0) * (255.0 / 219.0);
		r.gb = (cbcr - 16.0 / 255.0) * (255.0 / 224.0) - vec2(0.5);
	} else {
		r.r = y;
		r.gb = cbcr - vec2(0.5);
	}
	return r;
}

void fragment() {
	vec2 uv = clamp(UV, vec2(0.0), vec2(1.0));
	vec3 color;
	if (mode == 0) {
		ALBEDO = texture(rgb_texture, uv).rgb;
	} else {
		if (mode == 1) {
			color = normalize_ycbcr(texture(y_texture, uv).r, texture(cbcr_texture, uv).rg);
		} else {
			vec2 px = 1.0 / vec2(textureSize(ycbcr_texture, 0));
			vec2 parity = floor(mod(uv / px, 2.0));
			vec2 uv_u = uv - parity * vec2(1.0, 0.0) * px;
			vec2 uv_v = uv + (vec2(1.0, 0.0) - parity) * vec2(1.0, 0.0) * px;
			float y = texture(ycbcr_texture, uv).r;
			vec2 cbcr = vec2(texture(ycbcr_texture, clamp(uv_u, 0.0, 1.0)).g, texture(ycbcr_texture, clamp(uv_v, 0.0, 1.0)).g);
			color = normalize_ycbcr(y, cbcr);
		}
		// BT.709 YCbCr -> RGB
		color = mat3(vec3(1.0, 1.0, 1.0), vec3(0.0, -0.18732, 1.85560), vec3(1.57481, -0.46813, 0.0)) * color;
		ALBEDO = clamp(color, 0.0, 1.0);
	}
}
