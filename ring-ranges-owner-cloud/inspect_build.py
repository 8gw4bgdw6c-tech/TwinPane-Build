from pathlib import Path
import hashlib,json,struct
D=Path(__file__).resolve().parent;O=D/'output';B=O/'binaries';rows=[]
expected={'TPSystemVolume.o','TPSystemControls.o','TPShortcutRequests.o','TwinPaneSwift.o','TPGeometry.o','TPRingMaterialBridge.o','TPSceneHost.o','TPRuntimeSceneCapture0.o','TPRuntimeSceneCapture1.o','TPRuntimeWindowHook.o','TPRuntimeActiveSceneBootstrap.o','TPRuntimeApplications.o','TPRuntimeSettingsEntry.o','TwinPaneComponents.dylib','preferences/TwinPanePreferences','state-tests/TPGeometry.o','state-tests/TwinPaneStateSwift.o','state-tests/RingOwnedChecks'}
for p in sorted(B.rglob('*')):
    if not p.is_file() or p.name.endswith('.h'):continue
    rel=str(p.relative_to(B));assert rel in expected,rel
    b=p.read_bytes();magic,cpu,sub,kind,ncmd,sz,flags,res=struct.unpack_from('<8I',b)
    assert magic==0xfeedfacf and cpu==0x100000c and sub==0x80000002,(rel,hex(sub))
    want=6 if rel.endswith('.dylib') else 8 if rel=='preferences/TwinPanePreferences' else 2 if rel=='state-tests/RingOwnedChecks' else 1
    assert kind==want,(rel,kind,want)
    at=32;version=None;uuid=None;signed=False
    for _ in range(ncmd):
        cmd,n=struct.unpack_from('<II',b,at);assert n>=8 and at+n<=32+sz
        if cmd==0x32:
            platform,minimum,sdk=struct.unpack_from('<3I',b,at+8);version={'platform':platform,'minimum':minimum,'sdk':sdk}
            assert platform==2 and minimum==0x100300 and sdk in ((0x100300,0x120500) if rel=='state-tests/RingOwnedChecks' else (0x120500,)),(rel,version)
        if cmd==0x1b:uuid=b[at+8:at+24].hex()
        if cmd==0x1d:signed=True
        at+=n
    assert at==32+sz and version is not None
    # Classify any automatic linker signature; it is not a release signature.
    rows.append({'path':rel,'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'cpu_subtype':hex(sub),'filetype':kind,'version':version,'uuid':uuid,'code_signature_present':signed})
actual={r['path'] for r in rows}
abi_warnings=[]
for log in sorted(list(O.glob('*.stdout'))+list(O.glob('*.stderr'))):
    for line in log.read_text().splitlines():
        if 'incompatible arm64e abi' in line.lower():
            abi_warnings.append({'log':log.name,'line':line})
assert not abi_warnings,('Strict ABI warning boundary',abi_warnings)
dylib=(B/'TwinPaneComponents.dylib').read_bytes();prefs=(B/'preferences/TwinPanePreferences').read_bytes()
# Notification names emitted by current SpringBoard source.
status_names=[b'com.twinpane.settings.status.'+x for x in [b'received',b'presented',b'rejected',b'busy',b'noHost',b'noRing',b'staleEntry',b'presenterFailed',b'applicationUnavailable',b'sourceWindowHidden',b'sourceWindowMissing',b'multipleSourceWindows',b'sourceSceneMissing',b'windowRebindingFailed',b'windowBindingFailed',b'noActiveScene',b'multipleActiveScenes',b'activeSceneBridgeUnavailable',b'activeSceneBindingFailed']]
assert all(x in dylib for x in status_names)
assert all(x in prefs for x in status_names[-4:]), 'Active Scene errors must also be handled by Preferences'
# Accessibility identifiers assigned by the current Preferences controller.
status_texts=['TP_ACK_IDLE','TP_ACK_WAITING','TP_ACK_RECEIVED','TP_ACK_PRESENTED','TP_ACK_REJECTED','TP_ACK_BUSY','TP_ACK_TIMEOUT','TP_ACK_PRESENT_TIMEOUT','TP_ACK_BOOTSTRAP_WINDOW']
assert all(x.encode() in prefs for x in status_texts)
r={'status':'ALL_18_MACHO_AND_VISIBLE_SETTINGS_ACK_STRINGS_PASS' if actual==expected else 'PARTIAL_MACHO_OUTPUTS','missing':sorted(expected-actual),'artifacts':rows,'settings_diagnostic_ack_static_strings':True,'required_cpu_subtype':'0x80000002','incompatible_abi_warnings':abi_warnings,'runtime_abi_validated':False,'state_tests_executed':False,'product_package_install':False}
(O/'MACHO_READBACK.json').write_text(json.dumps(r,indent=2)+'\n');print(r['status'],'artifacts',len(rows),'missing',r['missing'])
raise SystemExit(0 if actual==expected else 1)
