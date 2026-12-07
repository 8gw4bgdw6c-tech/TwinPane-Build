from pathlib import Path
import hashlib,json,os,struct,subprocess
D=Path(__file__).resolve().parent;stage=Path(os.environ['TP_BUILD_STAGE']);O=D/'output';build=stage/'build'
rows=[]
for p in sorted(build.rglob('*')):
 if not p.is_file() or p.suffix not in ['.o','.dylib']:continue
 data=p.read_bytes();assert len(data)>=32
 h=struct.unpack_from('<8I',data);assert h[0]==0xfeedfacf,(p,h[0]);assert h[1]==0x0100000c and h[2]==0x80000002,(str(p),hex(h[1]),hex(h[2]))
 pos=32; cmds=[]; version=None; signed=False
 for _ in range(h[4]):
  c,n=struct.unpack_from('<II',data,pos);assert n>=8 and pos+n<=32+h[5]
  cmds.append(c)
  if c==0x32:
   platform,minos,sdk=struct.unpack_from('<3I',data,pos+8);version={'platform':platform,'min_os':minos,'sdk':sdk}
  if c==0x1d:signed=True
  pos+=n
 assert version and version['platform']==2 and version['min_os']==(16<<16|3<<8),(str(p),version)
 rows.append({'path':str(p.relative_to(stage)),'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest(),'cpu_subtype':hex(h[2]),'filetype':h[3],'version':version,'LC_CODE_SIGNATURE':signed})
expected={'build/TwinPaneSwift.o','build/TPGeometry.o','build/TPSceneHost.o','build/TPRuntimeSceneCapture0.o','build/TPRuntimeSceneCapture1.o','build/TPRuntimeWindowHook.o','build/TPRuntimeApplications.o','build/TPRuntimeSettingsEntry.o','build/TwinPaneComponents.dylib','build/preferences/TwinPanePreferences'}
actual={x['path'] for x in rows};assert actual==expected,{'missing':sorted(expected-actual),'extra':sorted(actual-expected)}
for x in rows:
 expected_type=8 if x['path']=='build/preferences/TwinPanePreferences' else (6 if x['path'].endswith('.dylib') else 1)
 assert x['filetype']==expected_type,(x['path'],x['filetype'],expected_type)
for binary in ['build/TwinPaneComponents.dylib','build/preferences/TwinPanePreferences']:
 p=stage/binary
 with (O/(Path(binary).name+'.otool.txt')).open('wb') as f:subprocess.run(['/usr/bin/otool','-L',str(p)],check=True,stdout=f)
 with (O/(Path(binary).name+'.symbols.txt')).open('wb') as f:subprocess.run(['/usr/bin/nm','-g',str(p)],check=True,stdout=f)
symbols=(O/'TwinPanePreferences.symbols.txt').read_text(errors='replace');assert 'TPPreferencesController' in symbols
report={'status':'ALL_TWINPANE_OBJECTS_AND_DYLIB_AND_PREFERENCES_BUNDLE_NATURAL_VERSIONED_ARM64E_STATIC_PASS_NOT_RUNTIME','artifacts':rows,'signature_load_commands':{x['path']:x['LC_CODE_SIGNATURE'] for x in rows if x['filetype'] in [6,8]},'product_executed':False,'package_created':False,'install_performed':False}
(O/'MACHO_READBACK.json').write_text(json.dumps(report,indent=2)+'\n');print(report['status']);print('MODERN_OBJECTS',sum(x['filetype']==1 for x in rows),'DYLIBS',sum(x['filetype']==6 for x in rows),'BUNDLES',sum(x['filetype']==8 for x in rows));print('SIGNATURE_LOAD_COMMANDS',json.dumps(report['signature_load_commands']))
