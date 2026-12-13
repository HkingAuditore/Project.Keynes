// Godot 4.6.2 GLES links a canvas base before MeshInstance2D / MultiMesh.
// Only pin base programs with no runtime rectangle draws. Remove the matching
// pins before moving any of these materials to a rect. Keep all attribute paths.
function pkFragmentHash(s) {
    let h = 0;
    for (let i = 0; i < s.length; ++i) h = Math.imul(h ^ s.charCodeAt(i), 16777619);
    return h >>> 0;
}
function pkBaseFragment(s, pins = {
    69925:0x594e1a47, 69668:0x8c7d91ab, 59200:0xb72943e3, 82827:0xce42f754,
    30449:0x9389a106, // trade vehicle
    65991:0x7ce5cd59, 56819:0x82cb473c, 28177:0x3c1035ae, // vegetation and shadow
    64716:0x825de7fd, 49237:0xebcc5e26, // fog mesh, desktop and mobile
    61942:0xfd8138da, 36298:0xd9c37866, // weather overlay and curtain
    46234:0xad14c3b7, 45975:0xaef7108a, // building macro mesh
    58078:0xbe1be7a1, 51131:0x01079d67 // resource ground cover and data overlay
}) {
    if (pins[s.length] === undefined || !s.startsWith('#version 300 es\n#define DISABLE_LIGHTING\n#define MATERIAL_UNIFORMS_USED\n') ||
        s.includes('#define USE_INSTANCING') || s.includes('#define USE_ATTRIBUTES') ||
        !s.includes('layout(location = 0) out vec4 frag_color;') || pkFragmentHash(s) !== pins[s.length]) return s;
    const start = s.indexOf('void main()');
    if (start < 0 || start !== s.lastIndexOf('void main()')) return s;
    return s.slice(0, start) + 'void main(){frag_color=vec4(0.0);}';
}
