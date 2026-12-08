from pathlib import Path
import hashlib,json,os,subprocess,tarfile,tempfile,time,shutil
D=Path(__file__).resolve().parent;OUT=D/'output';OUT.mkdir(exist_ok=True)
manifest=json.loads((D/'INPUT_MANIFEST.json').read_text());archive=D/'twinpane-stage.tar.gz'
if not archive.exists():
 chunks=sorted(D.glob('twinpane-stage.tar.gz.b64.*'));assert chunks and [p.name.rsplit('.',1)[-1] for p in chunks]==[f'{i:03d}' for i in range(len(chunks))];archive.write_bytes(__import__('base64').b64decode(''.join(p.read_text().strip() for p in chunks),validate=True))
meta=json.loads((D/'ARCHIVE.json').read_text());assert hashlib.sha256(archive.read_bytes()).hexdigest()==meta['sha256'] and archive.stat().st_size==meta['bytes']
root=Path(tempfile.mkdtemp(prefix='tp-xcode-build-',dir='/tmp'))
with tarfile.open(archive,'r:gz') as z:
 for m in z.getmembers():
  p=Path(m.name);assert m.isfile() and not p.is_absolute() and '..' not in p.parts
  q=root/p;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(z.extractfile(m).read())
stage=root/'stage'
for x in manifest['files']:
 p=stage/x['path'];assert p.is_file() and p.stat().st_size==x['bytes'] and hashlib.sha256(p.read_bytes()).hexdigest()==x['sha256']
assert len(manifest['files'])==70 and len([p for p in stage.rglob('*') if p.is_file()])==70
def run(name,argv,cwd=stage,env=None,check=True):
 t=time.monotonic()
 with (OUT/(name+'.stdout')).open('wb') as so,(OUT/(name+'.stderr')).open('wb') as se:p=subprocess.run(argv,cwd=cwd,env=env,stdout=so,stderr=se,timeout=1200)
 row={'command':argv,'exit':p.returncode,'seconds':round(time.monotonic()-t,3)};(OUT/(name+'.json')).write_text(json.dumps(row,indent=2)+'\n')
 if check:assert p.returncode==0,(name,p.returncode)
 return row
xcode=run('xcodebuild-version',['xcodebuild','-version'])
sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip();assert sdk.endswith('iPhoneOS18.5.sdk')
clang=subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip();tool=Path(clang).parent;clangxx=str(tool/'clang++');swiftc=str(tool/'swiftc');ld=str(tool/'ld');assert all(Path(x).exists() for x in [clangxx,swiftc,ld,'/usr/bin/otool','/usr/bin/shasum'])
s=(stage/'build-native.sh').read_text();rep={'/usr/bin/swiftc':swiftc,'/usr/bin/clang++':clangxx,'/usr/bin/clang ':clang+' ','/usr/bin/ld ':ld+' ','/usr/bin/otool':'/usr/bin/otool','/usr/bin/shasum':'/usr/bin/shasum','/var/mobile/theos/sdks/iPhoneOS16.5.sdk':sdk};counts={k:s.count(k) for k in rep};assert counts=={'/usr/bin/swiftc':2,'/usr/bin/clang++':6,'/usr/bin/clang ':1,'/usr/bin/ld ':1,'/usr/bin/otool':2,'/usr/bin/shasum':1,'/var/mobile/theos/sdks/iPhoneOS16.5.sdk':1},counts
for a,b in rep.items():s=s.replace(a,b)
localbuild=stage/'build-native-modern-cloud.sh';localbuild.write_text(s);localbuild.chmod(0o755);(OUT/'build-script-rewrite.json').write_text(json.dumps({'original_sha256':hashlib.sha256((stage/'build-native.sh').read_bytes()).hexdigest(),'generated_sha256':hashlib.sha256(s.encode()).hexdigest(),'replacements':counts},indent=2)+'\n')
env={**os.environ,'SDK':sdk,'CLANG':clang,'PATH':str(tool)+':'+os.environ['PATH']};commands=[]
for name,argv in [('compiler',[clang,'--version']),('swift',[swiftc,'--version'])]:commands.append(run(name,argv,env=env))
commands.append(run('sdk-build',['/bin/sh',str(localbuild)],env=env))
def copy_binaries():
 dest=OUT/'binaries';dest.mkdir(exist_ok=True)
 for p in sorted((stage/'build').rglob('*')):
  if p.is_file() and (p.suffix in ['.o','.dylib'] or p.relative_to(stage/'build').as_posix() == 'preferences/TwinPanePreferences'):
   q=dest/p.relative_to(stage/'build');q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q)
copy_binaries()
core=run('core-macho-inspection',['python3',str(D/'inspect_build.py')],cwd=D,env={**env,'TP_BUILD_STAGE':str(stage)});commands.append(core)
shutil.copyfile(OUT/'MACHO_READBACK.json',OUT/'CORE_MACHO_READBACK.json')
if core['exit']!=0:raise SystemExit(core['exit'])
# Use a standalone script; the Xcode iPhoneOS SDK intentionally lacks Preferences.framework.
(stage/'build-preferences.sh').write_text((stage/'build-preferences.sh').read_text())
pref=run('preferences-build',['/bin/sh','build-preferences.sh'],env=env,check=False);commands.append(pref)
if pref['exit']==0:
 fin=run('final-macho-inspection',['python3',str(D/'inspect_build.py')],cwd=D,env={**env,'TP_BUILD_STAGE':str(stage)});commands.append(fin)
 copy_binaries()
(OUT/'TOOLCHAIN.json').write_text(json.dumps({'xcode':xcode,'sdk':sdk,'clang':clang,'clangxx':clangxx,'swiftc':swiftc,'ld':ld,'target':'arm64e-apple-ios16.3','minimum_os':'16.3','commands':commands,'preferences_script_uses_host_resolved_dynamic_lookup':True},indent=2)+'\n')
if pref['exit']!=0:raise SystemExit(pref['exit'])
print('FULL_TWINPANE_AND_PREFERENCES_COMPONENTS_COMPILED_LINKED_NOT_PACKAGED_OR_RUN')
