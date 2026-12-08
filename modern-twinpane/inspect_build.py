from pathlib import Path
import hashlib,json,os,struct,subprocess
D=Path(__file__).resolve().parent;stage=Path(os.environ['TP_BUILD_STAGE']);O=D/'output';build=stage/'build';rows=[]
for p in sorted(build.rglob('*')):
 if not p.is_file() or (p.suffix not in ['.o','.dylib'] and p.relative_to(build).as_posix() != 'preferences/TwinPanePreferences'):continue
 b=p.read_bytes();assert len(b)>=32;h=struct.unpack_from('<8I',b);assert h[0]==0xfeedfacf and h[1]==0x0100000c and h[2]==0x80000002,(str(p),h[:4])
 pos=32;version=None;signed=False
 for _ in range(h[4]):
  c,n=struct.unpack_from('<II',b,pos);assert n>=8 and pos+n<=32+h[5]
  if c==0x32:
   platform,minos,sdk=struct.unpack_from('<3I',b,pos+8);version={'platform':platform,'min_os':minos,'sdk':sdk}
  if c==0x1d:signed=True
  pos+=n
 assert version and version['platform']==2 and version['min_os']==(16<<16|3<<8),(str(p),version)
 rows.append({'path':str(p.relative_to(stage)),'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'cpu_subtype':hex(h[2]),'filetype':h[3],'version':version,'LC_CODE_SIGNATURE':signed})
base={'build/TwinPaneSwift.o','build/TPGeometry.o','build/TPSceneHost.o','build/TPRuntimeSceneCapture0.o','build/TPRuntimeSceneCapture1.o','build/TPRuntimeWindowHook.o','build/TPRuntimeApplications.o','build/TPRuntimeSettingsEntry.o','build/TwinPaneComponents.dylib'};bundle='build/preferences/TwinPanePreferences';actual={x['path'] for x in rows};assert base<=actual and actual<=base|{bundle},{'missing':sorted(base-actual),'extra':sorted(actual-base-{bundle})}
for x in rows:
 want=8 if x['path']==bundle else 6 if x['path'].endswith('.dylib') else 1;assert x['filetype']==want,(x['path'],x['filetype'],want)
for rel in ['build/TwinPaneComponents.dylib']+([bundle] if bundle in actual else []):
 p=stage/rel
 with (O/(Path(rel).name+'.otool.txt')).open('wb') as f:subprocess.run(['/usr/bin/otool','-L',str(p)],check=True,stdout=f)
 with (O/(Path(rel).name+'.symbols.txt')).open('wb') as f:subprocess.run(['/usr/bin/nm','-g',str(p)],check=True,stdout=f)
if bundle in actual:assert 'TPPreferencesController' in (O/'TwinPanePreferences.symbols.txt').read_text(errors='replace')
report={'status':'CORE_AND_PREFERENCES_STATIC_PASS_NOT_RUNTIME' if bundle in actual else 'CORE_ONLY_PREFERENCES_NOT_BUILT','artifacts':rows,'signature_load_commands':{x['path']:x['LC_CODE_SIGNATURE'] for x in rows if x['filetype'] in [6,8]},'product_executed':False,'package_created':False,'install_performed':False}
(O/'MACHO_READBACK.json').write_text(json.dumps(report,indent=2)+'\n');print(report['status']);print('MODERN_OBJECTS',sum(x['filetype']==1 for x in rows),'DYLIBS',sum(x['filetype']==6 for x in rows),'BUNDLES',sum(x['filetype']==8 for x in rows));print('SIGNATURE_LOAD_COMMANDS',json.dumps(report['signature_load_commands']))
