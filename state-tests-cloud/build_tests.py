from pathlib import Path
import base64,hashlib,json,os,shutil,subprocess,tarfile,tempfile,time
D=Path(__file__).resolve().parent;O=D/'output';O.mkdir(exist_ok=True);B=D.parent/'state-current-cloud'
sha=lambda b:hashlib.sha256(b).hexdigest()
m=json.loads((B/'INPUT_MANIFEST.json').read_text());a=json.loads((B/'ARCHIVE.json').read_text());fix=json.loads((D/'FIX_MANIFEST.json').read_text())
b=base64.b64decode(''.join(p.read_text().strip() for p in sorted(B.glob('twinpane-stage.tar.gz.b64.*'))),validate=True)
assert sha(b)==a['sha256'];archive=O/'original-source.tar.gz';archive.write_bytes(b)
root=Path(tempfile.mkdtemp(prefix='TwinPaneStateTestCloud-'));S=root/'stage'
with tarfile.open(archive,'r:gz') as z:
    for x in z.getmembers():
        p=Path(x.name);assert x.isfile() and not p.is_absolute() and '..' not in p.parts
        q=root/p;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(z.extractfile(x).read())
for n,h in m['stage_files'].items():assert sha((S/n).read_bytes())==h,n
assert sha((S/'run-state-tests.sh').read_bytes())==fix['base_test_script_sha256']
script=(D/'run-state-tests.sh').read_text();assert sha(script.encode())==fix['corrected_script_sha256']
for n,h in fix['added_exact_real_sources'].items():assert sha((S/n).read_bytes())==h
assert script.count('command -v ldid >/dev/null\n')==1
script=script.split('command -v ldid >/dev/null\n')[0]+"printf 'STATE_TEST_EXECUTABLE_COMPILED_NOT_EXECUTED\\n'\n"
sdk=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip();v=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-version'],text=True).strip();assert v=='18.5'
clang=subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip();tool=Path(clang).parent
script=script.replace('/usr/bin/clang ',clang+' ').replace('/usr/bin/swiftc',str(tool/'swiftc'))
(S/'test-cloud.sh').write_text(script);(O/'GENERATED_SCRIPT.sh').write_text(script)
env={**os.environ,'SDK':sdk,'TP_MIN_IOS':'16.0','PATH':str(tool)+':'+os.environ['PATH']}
start=time.monotonic()
with (O/'compile.stdout').open('wb') as out,(O/'compile.stderr').open('wb') as err:cp=subprocess.run(['sh','test-cloud.sh'],cwd=S,env=env,stdout=out,stderr=err,timeout=900)
products=[]
for n in ('build/state-tests/TPGeometry.o','build/state-tests/RingOwnedChecks'):
    p=S/n
    if p.is_file():
        q=O/'binaries'/p.name;q.parent.mkdir(exist_ok=True);shutil.copyfile(p,q);products.append({'path':p.name,'bytes':len(q.read_bytes()),'sha256':sha(q.read_bytes())})
r={'status':'STATE_TEST_EXECUTABLE_COMPILE_LINK_PASS_NOT_EXECUTED' if cp.returncode==0 else 'STATE_TEST_COMPILE_FAILED','exit_code':cp.returncode,'seconds':round(time.monotonic()-start,3),'target':'arm64e-apple-ios16.0','sdk_version':v,'products':products,'all_92_input_sha256':m['stage_files'],'fix':fix,'state_tests_executed':False,'signing_or_installation':False}
(O/'RESULT.json').write_text(json.dumps(r,indent=2)+'\n');print(r['status'],r['seconds'],flush=True)
raise SystemExit(cp.returncode)
