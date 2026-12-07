from pathlib import Path
import base64,hashlib,json,os,subprocess,tarfile,tempfile,time
D=Path(__file__).resolve().parent
OUT=D/'output'; OUT.mkdir(exist_ok=True)
manifest=json.loads((D/'INPUT_MANIFEST.json').read_text())
archive=D/'twinpane-stage.tar.gz'
if not archive.exists():
    chunks=sorted(D.glob('twinpane-stage.tar.gz.b64.*'))
    assert len(chunks)==3 and [p.name.rsplit('.',1)[-1] for p in chunks]==['000','001','002']
    encoded=''.join(p.read_text().strip() for p in chunks)
    archive.write_bytes(base64.b64decode(encoded,validate=True))
meta=json.loads((D/'ARCHIVE.json').read_text())
assert hashlib.sha256(archive.read_bytes()).hexdigest()==meta['sha256'] and archive.stat().st_size==meta['bytes']
root=Path(tempfile.mkdtemp(prefix='tp-xcode-build-',dir='/tmp'))
with tarfile.open(archive,'r:gz') as t:
    for m in t.getmembers():
        p=Path(m.name)
        assert m.isfile() and not p.is_absolute() and '..' not in p.parts
        dest=root/p
        dest.parent.mkdir(parents=True,exist_ok=True)
        with t.extractfile(m) as src: dest.write_bytes(src.read())
stage=root/'stage'
for x in manifest['files']:
    p=stage/x['path'];assert p.is_file() and p.stat().st_size==x['bytes'] and hashlib.sha256(p.read_bytes()).hexdigest()==x['sha256']
for p in stage.rglob('*'):
    if p.is_file(): assert p.relative_to(stage).as_posix() in {x['path'] for x in manifest['files']}
def run(name,argv,cwd=stage,env=None):
    started=time.monotonic()
    with (OUT/(name+'.stdout')).open('wb') as so,(OUT/(name+'.stderr')).open('wb') as se:
        p=subprocess.run(argv,cwd=cwd,env=env,stdout=so,stderr=se,timeout=1200)
    row={'command':argv,'exit':p.returncode,'seconds':round(time.monotonic()-started,3)}
    (OUT/(name+'.json')).write_text(json.dumps(row,indent=2)+'\n')
    assert p.returncode==0,(name,p.returncode)
    return row
xcode=run('xcodebuild-version',['xcodebuild','-version']).copy()
sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
assert sdk.endswith('iPhoneOS18.5.sdk'),sdk
clang=subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip()
clangxx=clang[:-5]+'clang++' if clang.endswith('/clang') else str(Path(clang).with_name('clang++'))
swiftc=clang[:-5]+'swiftc' if clang.endswith('/clang') else str(Path(clang).with_name('swiftc'))
ld=str(Path(clang).with_name('ld'));otool='/usr/bin/otool';shasum='/usr/bin/shasum'
assert all(Path(x).exists() for x in [clang,clangxx,swiftc,ld,otool,shasum])
s=(stage/'build-native.sh').read_text(); replacements={'/usr/bin/swiftc':swiftc,'/usr/bin/clang++':clangxx,'/usr/bin/clang ':clang+' ','/usr/bin/ld ':ld+' ','/usr/bin/otool':otool,'/usr/bin/shasum':shasum,'/var/mobile/theos/sdks/iPhoneOS16.5.sdk':sdk}
counts={k:s.count(k) for k in replacements};assert counts['/usr/bin/swiftc']==2 and counts['/usr/bin/clang++']==6 and counts['/usr/bin/clang ']==1 and counts['/usr/bin/ld ']==1 and counts['/usr/bin/otool']==2 and counts['/usr/bin/shasum']==1 and counts['/var/mobile/theos/sdks/iPhoneOS16.5.sdk']==1,counts
for a,b in replacements.items():s=s.replace(a,b)
localbuild=stage/'build-native-modern-cloud.sh';localbuild.write_text(s);localbuild.chmod(0o755)
(OUT/'build-script-rewrite.json').write_text(json.dumps({'original_sha256':hashlib.sha256((stage/'build-native.sh').read_bytes()).hexdigest(),'generated_sha256':hashlib.sha256(s.encode()).hexdigest(),'replacements':counts,'only_paths_and_tool_locations_changed':True},indent=2)+'\n')
env={**os.environ,'SDK':sdk,'CLANG':clang,'PATH':str(Path(clang).parent)+':'+os.environ['PATH']}
commands=[]
for name,argv in [('compiler', [clang,'--version']),('swift', [swiftc,'--version']),('sdk-build', ['/bin/sh',str(localbuild)]),('preferences-build', ['/bin/sh','build-preferences.sh'])]:
    if name=='preferences-build':env['CLANG']=clang
    commands.append(run(name,argv,env=env))
inspect=run('macho-inspection',['python3',str(D/'inspect_build.py')],cwd=D,env={**env,'TP_BUILD_STAGE':str(stage)})
commands.append(inspect)
import shutil
binary_out=OUT/'binaries';binary_out.mkdir()
for p in sorted((stage/'build').rglob('*')):
    if p.is_file() and p.suffix in ['.o','.dylib']:
        dest=binary_out/p.relative_to(stage/'build');dest.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,dest)
(OUT/'TOOLCHAIN.json').write_text(json.dumps({'xcode':xcode,'sdk':sdk,'clang':clang,'clangxx':clangxx,'swiftc':swiftc,'ld':ld,'target':'arm64e-apple-ios16.3','minimum_os':'16.3','commands':commands},indent=2)+'\n')
print('FULL_TWINPANE_AND_PREFERENCES_COMPONENTS_COMPILED_LINKED_NOT_PACKAGED_OR_RUN')
