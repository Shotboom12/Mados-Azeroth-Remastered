# BANC2 : SceneCompositeBanks.comp.hlsl -> SceneCompositeBanks.spv.h (glslang HLSL, Vulkan 1.0, sortie Rgba8 comme SceneComposite).
# A lancer depuis ce dossier : python regenerer-banc2.py <dossier temporaire>
import struct, subprocess, sys, os
B = r"C:\VulkanSDK\1.4.363.0\Bin" + "\\"
tmp = os.path.join(sys.argv[1], 'banc2.spv')
r = subprocess.run([B + 'glslangValidator.exe', '-V', '-D', '-S', 'comp', '-e', 'CSMain', '--target-env', 'vulkan1.0',
                    '-Os', '-o', tmp, 'SceneCompositeBanks.comp.hlsl'], capture_output=True, text=True)
if r.returncode: sys.exit(r.stdout + r.stderr)
w = list(struct.unpack('<%dI' % (os.path.getsize(tmp) // 4), open(tmp, 'rb').read()))
i = 5
while i < len(w):
    n = w[i] >> 16
    if (w[i] & 0xffff) == 25 and n == 9 and w[i + 7] == 2: w[i + 8] = 4   # OpTypeImage de stockage : Rgba8
    i += n
open(tmp, 'wb').write(struct.pack('<%dI' % len(w), *w))
v = subprocess.run([B + 'spirv-val.exe', '--target-env', 'vulkan1.0', tmp], capture_output=True, text=True)
lines = ['// Generated SPIR-V of SceneCompositeBanks.comp.hlsl (Claude BANC2); storage format Rgba8, Vulkan 1.0.',
         'static const uint32_t kSceneCompositeBanks[]={']
lines += [','.join('0x%xu' % x for x in w[o:o + 8]) + ',' for o in range(0, len(w), 8)] + ['};']
open('SceneCompositeBanks.spv.h', 'wb').write(('\r\n'.join(lines) + '\r\n').encode('ascii'))
print(len(w), 'mots', 'valide' if v.returncode == 0 else v.stdout + v.stderr)
