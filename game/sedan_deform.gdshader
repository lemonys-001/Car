shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 base_color : source_color = vec4(1.0);
uniform sampler2D color_texture : source_color, filter_linear_mipmap;
uniform bool has_color_texture = false;
uniform float base_metallic = 0.0;
uniform float base_roughness = 0.5;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap;
uniform bool has_normal_texture = false;
uniform float normal_strength = 1.0;
uniform float emission_strength = 0.0;
uniform vec3 offsets[16];

vec3 interpolate_cross_section(vec3 a, vec3 b, vec3 c, vec3 d, float x, float y) {
    return mix(mix(a, b, x), mix(c, d, x), y);
}
void vertex() {
    // Nodes 0..7 represent the passenger frame. The separate rear and front
    // end nodes at 8..15 come directly from the simulated crush structures.
    float x = clamp((VERTEX.x + 0.72) / 1.44, 0.0, 1.0);
    float y = clamp((VERTEX.y - 0.72) / 0.65, 0.0, 1.0);
    vec3 rear_frame = interpolate_cross_section(offsets[0], offsets[1], offsets[4], offsets[5], x, y);
    vec3 front_frame = interpolate_cross_section(offsets[2], offsets[3], offsets[6], offsets[7], x, y);
    vec3 rear_tip = interpolate_cross_section(offsets[8], offsets[9], offsets[10], offsets[11], x, y);
    vec3 front_tip = interpolate_cross_section(offsets[12], offsets[13], offsets[14], offsets[15], x, y);
    vec3 displacement;
    if (VERTEX.z < -1.45) {
        displacement = mix(rear_frame, rear_tip, clamp((-1.45 - VERTEX.z) / 0.57, 0.0, 1.0));
    } else if (VERTEX.z > 1.45) {
        displacement = mix(front_frame, front_tip, clamp((VERTEX.z - 1.45) / 0.57, 0.0, 1.0));
    } else {
        displacement = mix(rear_frame, front_frame, (VERTEX.z + 1.45) / 2.9);
    }
    VERTEX += displacement;
}
void fragment() {
    vec4 color = base_color;
    if (has_color_texture) color *= texture(color_texture, UV);
    ALBEDO = color.rgb;
    EMISSION = vec3(1.0, 0.92, 0.78) * emission_strength;
    METALLIC = base_metallic;
    ROUGHNESS = base_roughness;
    if (has_normal_texture) {
        NORMAL_MAP = texture(normal_texture, UV).rgb;
        NORMAL_MAP_DEPTH = normal_strength;
    }
    //ALPHA_CODE
}
