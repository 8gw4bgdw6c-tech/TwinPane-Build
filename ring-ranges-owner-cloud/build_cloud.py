from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import base64,hashlib,json,os,shutil,subprocess,tarfile,tempfile,time
D=Path(__file__).resolve().parent;O=D/'output';O.mkdir(exist_ok=True)
sha=lambda b:hashlib.sha256(b).hexdigest()
manifest=json.loads((D/'INPUT_MANIFEST.json').read_text());meta=json.loads((D/'ARCHIVE.json').read_text())
chunks=sorted(D.glob('twinpane-stage.tar.gz.b64.*'))
assert [p.suffix[1:] for p in chunks]==[f'{i:03d}' for i in range(len(chunks))] and chunks
archive=D/'twinpane-stage.tar.gz';data=base64.b64decode(''.join(p.read_text().strip() for p in chunks),validate=True)
assert len(data)==meta['bytes'] and sha(data)==meta['sha256'];archive.write_bytes(data)
root=Path(tempfile.mkdtemp(prefix='TwinPaneStateCloud-'));stage=root/'stage'
with tarfile.open(archive,'r:gz') as z:
    for m in z.getmembers():
        p=Path(m.name);assert m.isfile() and not p.is_absolute() and '..' not in p.parts
        b=z.extractfile(m).read();q=root/p;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(b)
assert len(manifest['stage_files'])==123
assert {str(p.relative_to(stage)) for p in stage.rglob('*') if p.is_file()}==set(manifest['stage_files'])
for n,h in manifest['stage_files'].items():assert sha((stage/n).read_bytes())==h,n
(O/'INPUT_READBACK.json').write_text(json.dumps({'stage_sha256':manifest['stage_files'],'archive':meta,'stage_seal_sha256':manifest['stage_seal_sha256']},indent=2)+'\n')
def run(label,argv,cwd=stage,env=None):
    start=time.monotonic()
    with (O/(label+'.stdout')).open('wb') as out,(O/(label+'.stderr')).open('wb') as err:
        cp=subprocess.run(argv,cwd=cwd,env=env,stdout=out,stderr=err,timeout=1000)
    row={'argv':argv,'exit_code':cp.returncode,'seconds':round(time.monotonic()-start,3)}
    (O/(label+'.json')).write_text(json.dumps(row,indent=2)+'\n');print(label,'exit',cp.returncode,flush=True)
    return row
# Test inputs are sealed separately; changing a fixture requires an explicit new manifest.
test_hashes=json.loads((D/'TEST_INPUTS_SHA256.json').read_text())
for n,h in test_hashes.items():assert sha((D/n).read_bytes())==h,n
native_control=run('pinned-native-control-flow',
    ['python3','-B',str(D/'tests/run_tests.py')],cwd=D,
    env={**os.environ,'TP_TEST_STAGE':str(stage)})
assert native_control['exit_code']==0,native_control
contract=run('shortcut-source-contract',
    ['python3','-B',str(D/'tests/check_shortcut_contracts.py')],cwd=D,
    env={**os.environ,'TP_TEST_STAGE':str(stage)})
assert contract['exit_code']==0,contract
system_shortcuts=run('system-shortcuts-source-contract',
    ['python3','-B',str(D/'tests/check_system_shortcuts.py')],cwd=D,
    env={**os.environ,'TP_TEST_STAGE':str(stage)})
assert system_shortcuts['exit_code']==0,system_shortcuts
settings_ui=run('settings-ui-source-contract',
    ['python3','-B',str(D/'tests/check_settings_ui.py'),'--stage',str(stage)],cwd=D)
assert settings_ui['exit_code']==0,settings_ui
xcode=run('xcode-version',['xcodebuild','-version']);assert xcode['exit_code']==0
assert 'Xcode 16.4' in (O/'xcode-version.stdout').read_text()
sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip()
sdkver=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-version'],text=True).strip();assert sdkver=='18.5',sdkver
clang=subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip();tool=Path(clang).parent
rep={'/usr/bin/swiftc':str(tool/'swiftc'),'/usr/bin/clang++':str(tool/'clang++'),'/usr/bin/clang ':clang+' ','/usr/bin/ld ':str(tool/'ld')+' '}
env={**os.environ,'SDK':sdk,'TP_MIN_IOS':'16.3','TP_BUILD_MODE':'release','CLANG':clang,'PATH':str(tool)+':'+os.environ['PATH']}
rewrite={}
for name in ('build-native.sh','run-state-tests.sh'):
    text=(stage/name).read_text();original=sha(text.encode())
    if name=='run-state-tests.sh':
        assert text.count('command -v ldid >/dev/null\n')==1
        text=text.split('command -v ldid >/dev/null\n')[0]+"printf 'STATE_TEST_EXECUTABLE_COMPILED_NOT_SIGNED_OR_EXECUTED\\n'\n"
    counts={a:text.count(a) for a in rep}
    for a,b in rep.items():text=text.replace(a,b)
    path=stage/(name.removesuffix('.sh')+'-cloud.sh');path.write_text(text)
    shutil.copyfile(path,O/path.name)
    rewrite[name]={'original_sha256':original,'generated_sha256':sha(text.encode()),'compiler_path_replacements':counts,'test_execution_removed':name=='run-state-tests.sh'}
(O/'BUILD_ADAPTATION.json').write_text(json.dumps(rewrite,indent=2)+'\n')
steps=[native_control,contract,system_shortcuts,settings_ui]
steps.append(run('swift-version',[str(tool/'swiftc'),'--version'],env=env))
steps.append(run('clang-version',[clang,'--version'],env=env))
# Both targets write layout, tmp and module-cache. Isolate before starting either.
state_stage=shutil.copytree(stage,root/'state-work'/'stage')
with ThreadPoolExecutor(max_workers=1) as pool:
    state_job=pool.submit(run,'state-tests-compile',['sh','run-state-tests-cloud.sh'],cwd=state_stage,env=env)
    steps.append(run('core-build',['sh','build-native-cloud.sh'],env=env))
    steps.append(run('preferences-build',['sh','build-preferences.sh'],env=env))
    steps.append(state_job.result())
shutil.copytree(state_stage/'build/state-tests',stage/'build/state-tests')
products=[]
for p in sorted((stage/'build').rglob('*')):
    if p.is_file() and (p.suffix in ('.o','.dylib') or p.name in ('RingOwnedChecks','TwinPanePreferences','TwinPane-Swift.h')):
        n=p.relative_to(stage/'build');q=O/'binaries'/n;q.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(p,q)
        products.append({'path':str(n),'bytes':p.stat().st_size,'sha256':sha(p.read_bytes())})
shutil.copytree(stage/'build/layout',O/'layout')
readback=run('macho-inspection',['python3','-B',str(D/'inspect_build.py')],cwd=D,env=env)
result={'status':'CLOUD_COMPILE_LINK_PASS_NOT_EXECUTED' if all(x['exit_code']==0 for x in steps+[readback]) else 'CLOUD_BUILD_FAILED_NO_AUTO_RETRY','xcode':'16.4','sdk':sdk,'sdk_version':sdkver,'target':'arm64e-apple-ios16.3','steps':steps+[readback],'products':products,'state_tests_executed':False,'product_signed_packaged_installed':False}
(O/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n');print(result['status'],flush=True)
raise SystemExit(0 if result['status']=='CLOUD_COMPILE_LINK_PASS_NOT_EXECUTED' else 1)
