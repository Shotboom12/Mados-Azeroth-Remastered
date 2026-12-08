# COMPO1 (Claude 2026-12-07) : SceneComposite + SceneCompositeBanks -> .spv.h (glslang HLSL, Vulkan 1.0, sortie Rgba8).
# La sortie est lue sur place : format Rgba8 ecrit dans le SPIR-V, capacite StorageImageReadWithoutFormat retiree.
# A lancer depuis ce dossier : python regenerer-compo1.py <dossier temporaire>
import struct, subprocess, sys, os
B = r"C:\VulkanSDK\1.4.363.0\Bin" + "\\"
for name, var, head in (('SceneComposite', 'kSceneComposite', '// Generated SPIR-V; storage format validated for Vulkan 1.0. Claude COMPO1: frame read in place.'),
                        ('SceneCompositeBanks', 'kSceneCompositeBanks', '// Generated SPIR-V of SceneCompositeBanks.comp.hlsl (Claude BANC2, COMPO1); storage format Rgba8, Vulkan 1.0.')):
    tmp = os.path.join(sys.argv[1], name + '.spv')
    r = subprocess.run([B + 'glslangValidator.exe', '-V', '-D', '-S', 'comp', '-e', 'CSMain', '--target-env', 'vulkan1.0',
                        '-Os', '-o', tmp, name + '.comp.hlsl'], capture_output=True, text=True)
    if r.returncode: sys.exit(r.stdout + r.stderr)
    w = list(struct.unpack('<%dI' % (os.path.getsize(tmp) // 4), open(tmp, 'rb').read()))
    out = w[:5]; i = 5; storage = 0
    while i < len(w):
        n = w[i] >> 16; ins = w[i:i + n]
        if (ins[0] & 0xffff) == 17 and n == 2 and ins[1] == 55: i += n; continue   # OpCapability StorageImageReadWithoutFormat
        if (ins[0] & 0xffff) == 25 and n == 9 and ins[7] == 2: ins[8] = 4; storage += 1  # OpTypeImage de stockage : Rgba8
        out += ins; i += n
    if storage != 1: sys.exit('%s : %d images de stockage (attendu 1)' % (name, storage))
    open(tmp, 'wb').write(struct.pack('<%dI' % len(out), *out))
    v = subprocess.run([B + 'spirv-val.exe', '--target-env', 'vulkan1.0', tmp], capture_output=True, text=True)
    if v.returncode: sys.exit(name + ' invalide : ' + v.stdout + v.stderr)
    lines = [head, 'static const uint32_t %s[]={' % var]
    lines += [','.join('0x%xu' % x for x in out[o:o + 8]) + ',' for o in range(0, len(out), 8)] + ['};']
    open(name + '.spv.h', 'wb').write(('\r\n'.join(lines) + '\r\n').encode('ascii'))
    print(name, len(out), 'mots, valide')
