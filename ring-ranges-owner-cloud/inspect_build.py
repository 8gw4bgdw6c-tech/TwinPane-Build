from pathlib import Path
import hashlib,json,struct
D=Path(__file__).resolve().parent;O=D/'output';B=O/'binaries';rows=[]
expected={'TwinPaneSwift.o','TPGeometry.o','TPRingMaterialBridge.o','TPSceneHost.o','TPRuntimeSceneCapture0.o','TPRuntimeSceneCapture1.o','TPRuntimeWindowHook.o','TPRuntimeApplications.o','TPRuntimeSettingsEntry.o','TwinPaneComponents.dylib','preferences/TwinPanePreferences','state-tests/TPGeometry.o','state-tests/RingOwnedChecks'}
for p in sorted(B.rglob('*')):
    if not p.is_file() or p.name.endswith('.h'):continue
    rel=str(p.relative_to(B));assert rel in expected,rel
    b=p.read_bytes();magic,cpu,sub,kind,ncmd,sz,flags,res=struct.unpack_from('<8I',b)
    assert (magic,cpu,sub)==(0xfeedfacf,0x100000c,0x80000002),(rel,hex(sub))
    want=6 if rel.endswith('.dylib') else 8 if rel=='preferences/TwinPanePreferences' else 2 if rel=='state-tests/RingOwnedChecks' else 1
    assert kind==want,(rel,kind,want)
    at=32;version=None;uuid=None;signed=False
    for _ in range(ncmd):
        cmd,n=struct.unpack_from('<II',b,at);assert n>=8 and at+n<=32+sz
        if cmd==0x32:
            platform,minimum,sdk=struct.unpack_from('<3I',b,at+8);version={'platform':platform,'minimum':minimum,'sdk':sdk}
            assert platform==2 and minimum==0x100000 and sdk==(0x100000 if rel=='state-tests/RingOwnedChecks' else 0x120500),(rel,version)
        if cmd==0x1b:uuid=b[at+8:at+24].hex()
        if cmd==0x1d:signed=True
        at+=n
    assert at==32+sz and version is not None
    if kind in (6,8):assert not signed,(rel,'unexpected product signing')
    rows.append({'path':rel,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'cpu_subtype':hex(sub),'filetype':kind,'version':version,'uuid':uuid,'code_signature_present':signed})
actual={r['path'] for r in rows}
r={'status':'ALL_13_MACHO_STATIC_PASS' if actual==expected else 'PARTIAL_MACHO_OUTPUTS','missing':sorted(expected-actual),'artifacts':rows,'state_tests_executed':False,'product_package_install':False}
(O/'MACHO_READBACK.json').write_text(json.dumps(r,indent=2)+'\n');print(r['status'],'artifacts',len(rows),'missing',r['missing'])
raise SystemExit(0 if actual==expected else 1)
