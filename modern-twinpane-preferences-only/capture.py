from pathlib import Path
import hashlib,json,os,subprocess,time,struct
D=Path(__file__).resolve().parent;O=D/'output';O.mkdir(exist_ok=True)
SRC=D/'TPPreferencesController.m';expected='eb1acc2585f1634c0402ccf37625a1fe477fffa2cbe5f4a1b8a0e97b3def71c0'
assert SRC.is_file() and hashlib.sha256(SRC.read_bytes()).hexdigest()==expected
assert os.environ.get('DEVELOPER_DIR')=='/Applications/Xcode_16.4.app/Contents/Developer'
SDK=subprocess.check_output(['xcrun','--sdk','iphoneos','--show-sdk-path'],text=True).strip();assert SDK.endswith('/iPhoneOS18.5.sdk'),SDK
CLANG=subprocess.check_output(['xcrun','--sdk','iphoneos','--find','clang'],text=True).strip();assert Path(CLANG).is_file()
def run(name,argv,check=True):
 t=time.monotonic()
 with (O/(name+'.stdout')).open('wb') as so,(O/(name+'.stderr')).open('wb') as se:p=subprocess.run(argv,cwd=D,stdout=so,stderr=se,timeout=300)
 row={'argv':argv,'exit':p.returncode,'seconds':round(time.monotonic()-t,3)};(O/(name+'.json')).write_text(json.dumps(row,indent=2)+'\n')
 if check:assert p.returncode==0,(name,p.returncode)
 return row
run('xcode-version',['xcodebuild','-version']);run('compiler-version',[CLANG,'--version'])
BASE=[CLANG,'-target','arm64e-apple-ios16.3','-isysroot',SDK,'-fobjc-arc','-fblocks','-Wall','-Wextra','-Werror','-O2']
run('compile',BASE+['-c','TPPreferencesController.m','-o','TPPreferencesController.o'])
run('link',BASE+['-bundle','TPPreferencesController.o','-framework','UIKit','-framework','Foundation','-framework','CoreFoundation','-Wl,-undefined,dynamic_lookup','-Wl,-no_adhoc_codesign','-o','TwinPanePreferences'])
run('otool',['/usr/bin/otool','-hvl','TwinPanePreferences']);run('dependencies',['/usr/bin/otool','-L','TwinPanePreferences']);run('symbols',['/usr/bin/nm','-g','TwinPanePreferences'])
b=Path('TwinPanePreferences').read_bytes();h=struct.unpack_from('<8I',b);assert h[0]==0xfeedfacf and h[1]==0x0100000c and h[2]==0x80000002 and h[3]==8,h[:4]
pos=32;version=None;sig=False
for _ in range(h[4]):
 c,n=struct.unpack_from('<II',b,pos);assert n>=8 and pos+n<=32+h[5]
 if c==0x32:version=struct.unpack_from('<3I',b,pos+8)
 if c==0x1d:sig=True
 pos+=n
assert version and version==(2,0x100300,0x120500),version
sym=(O/'symbols.stdout').read_text();assert 'TPPreferencesController' in sym
shutil=None
import shutil
shutil.copyfile('TwinPanePreferences',O/'TwinPanePreferences')
receipt={'status':'PREFERENCES_BUNDLE_COMPILE_LINK_AND_MACHO_IDENTITY_PASS_NOT_SETTINGS_RUNTIME','source_sha256':hashlib.sha256(SRC.read_bytes()).hexdigest(),'toolchain':{'xcode':(O/'xcode-version.stdout').read_text(),'clang':(O/'compiler-version.stdout').read_text(),'sdk':SDK},'mach_o':{'bytes':len(b),'sha256':hashlib.sha256(b).hexdigest(),'cpu_subtype':hex(h[2]),'filetype':h[3],'build_version':version,'LC_CODE_SIGNATURE':sig},'runtime_executed':False,'installed':False,'signed':False,'package_built':False}
(O/'READBACK.json').write_text(json.dumps(receipt,indent=2)+'\n');print(json.dumps(receipt,indent=2))
