#!/usr/bin/env python3
"""Pure-Python Xcode project generator. No tools, SDK lookup or compilation."""
import argparse, hashlib, json, pathlib, plistlib, re, shlex, shutil
from xml.etree import ElementTree as ET

HERE = pathlib.Path(__file__).resolve().parent

def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def ident(name): return hashlib.sha256(name.encode()).hexdigest()[:24].upper()
def serialize(value, depth=0):
    tab='\t'*depth
    if isinstance(value, dict):
        return '{\n'+''.join(tab+'\t'+json.dumps(str(k))+' = '+serialize(v,depth+1)+';\n' for k,v in value.items())+tab+'}'
    if isinstance(value, list):
        return '(\n'+''.join(tab+'\t'+serialize(v,depth+1)+',\n' for v in value)+tab+')'
    return json.dumps(str(value))

def generate(stage, tests, output):
    stage=stage.resolve(); tests=tests.resolve(); output=output.resolve()
    if output.exists(): raise ValueError('Output must not exist; never overwrite a prior project/result')
    script=(stage/'run-state-tests.sh').read_text()
    lines=script.replace('\\\n',' ').splitlines()
    invocations=[shlex.split(line) for line in lines if line.startswith('/usr/bin/swiftc ') and '-emit-object' in line]
    if len(invocations)!=1: raise ValueError('Expected one explicit state-test Swift compilation')
    swift=[x for x in invocations[0] if x.endswith('.swift')]
    if len(swift)!=len(set(swift)) or 'ui/Tests/RingOwnedChecks.swift' not in swift:
        raise ValueError('Unexpected duplicate/incomplete Swift source set')
    components=re.findall(r'for COMPONENT in ([^;\n]+); do',script)
    if len(components)!=1: raise ValueError('Expected explicit native fixture component loop')
    native=['source/TPGeometry.c','native/TPRingMaterialBridge.m']+['native/'+n+'.mm' for n in shlex.split(components[0])]
    framework_tokens=[shlex.split(line) for line in lines if '-framework Foundation' in line]
    if len(framework_tokens)!=1: raise ValueError('Expected explicit native framework link set')
    tokens=framework_tokens[0]; frameworks=[tokens[i+1] for i,x in enumerate(tokens) if x=='-framework']
    if '-lc++' not in tokens: raise ValueError('Expected established libc++ link input')
    for name in swift+native:
        if pathlib.PurePosixPath(name).is_absolute() or '..' in pathlib.PurePosixPath(name).parts or not (stage/name).is_file():
            raise ValueError('Invalid declared source: '+name)
    required=['TPTriggerEditorFixture.swift','TPTriggerEditorUITests.swift','TPCardGestureFixture.swift','TPOuterCardUITests.swift']
    for n in required:
        if not (tests/n).is_file(): raise ValueError('Missing '+n)
    source_manifest={n:digest(stage/n) for n in swift+native}
    # Copy all existing headers beside the exact compiled sources. No root edits.
    output.mkdir(parents=True)
    shutil.copytree(stage,output/'Inputs/stage')
    (output/'Inputs/fixture').mkdir()
    for n in required: shutil.copyfile(tests/n,output/'Inputs/fixture'/n)
    shutil.copyfile(HERE/'FixtureApp.swift',output/'Inputs/fixture/FixtureApp.swift')
    owned=output/'Inputs/stage/ui/Tests/RingOwnedChecks.swift'
    original=owned.read_text()
    if original.count('@main\n')!=1: raise ValueError('Unexpected RingOwnedChecks entry; refuse double-main')
    owned.write_text(original.replace('@main\n','',1))
    # Only remove the console @main attribute; compile its established test
    # declarations and references but never invoke that console main or CloudMain.
    app_sources=['Inputs/stage/'+n for n in swift+native]+['Inputs/fixture/FixtureApp.swift','Inputs/fixture/TPTriggerEditorFixture.swift','Inputs/fixture/TPCardGestureFixture.swift']
    # A single-file Swift and an Objective-C++ source share this stem. Give
    # the compiled UI-test copy its own object name, without changing its bytes.
    entry='Inputs/stage/native/TPRuntimeSettingsEntry.mm'
    alias='Inputs/stage/native/TPRuntimeSettingsEntryBridge.mm'
    shutil.copyfile(output/entry,output/alias)
    app_sources[app_sources.index(entry)]=alias
    ui_sources=['Inputs/fixture/TPTriggerEditorUITests.swift','Inputs/fixture/TPOuterCardUITests.swift']
    objects={}
    def obj(label,isa,**kwargs):
        key=ident(label)
        if key in objects: raise ValueError('Duplicate object '+label)
        objects[key]={'isa':isa,**kwargs}; return key
    app_id=ident('target-app'); ui_id=ident('target-ui')
    app_product=obj('product-app','PBXFileReference',explicitFileType='wrapper.application',path='TPTriggerEditor.app',sourceTree='BUILT_PRODUCTS_DIR')
    ui_product=obj('product-ui','PBXFileReference',explicitFileType='wrapper.cfbundle',path='TPTriggerEditorUITests.xctest',sourceTree='BUILT_PRODUCTS_DIR')
    all_refs=[]
    def sources_phase(label,paths):
        builds=[]
        for path in paths:
            ext=pathlib.Path(path).suffix
            typ={'.swift':'sourcecode.swift','.c':'sourcecode.c.c','.m':'sourcecode.c.objc','.mm':'sourcecode.cpp.objcpp'}[ext]
            ref=obj('ref-'+path,'PBXFileReference',lastKnownFileType=typ,path=path,sourceTree='SOURCE_ROOT')
            all_refs.append(ref)
            extra={'settings':{'COMPILER_FLAGS':'-fno-modules'}} if ext=='.mm' else {}
            builds.append(obj('build-'+path,'PBXBuildFile',fileRef=ref,**extra))
        return obj(label,'PBXSourcesBuildPhase',buildActionMask='2147483647',files=builds,runOnlyForDeploymentPostprocessing='0')
    app_phase=sources_phase('sources-app',app_sources); ui_phase=sources_phase('sources-ui',ui_sources)
    framework_refs=[]; framework_builds=[]
    for name in frameworks:
        ref=obj('framework-'+name,'PBXFileReference',lastKnownFileType='wrapper.framework',name=name+'.framework',path='System/Library/Frameworks/'+name+'.framework',sourceTree='SDKROOT')
        framework_refs.append(ref); framework_builds.append(obj('link-'+name,'PBXBuildFile',fileRef=ref))
    app_links=obj('frameworks-app','PBXFrameworksBuildPhase',buildActionMask='2147483647',files=framework_builds,runOnlyForDeploymentPostprocessing='0')
    ui_links=obj('frameworks-ui','PBXFrameworksBuildPhase',buildActionMask='2147483647',files=[],runOnlyForDeploymentPostprocessing='0')
    products=obj('products','PBXGroup',name='Products',children=[app_product,ui_product],sourceTree='<group>')
    group=obj('main-group','PBXGroup',children=all_refs+framework_refs+[products],sourceTree='<group>')
    common={'SDKROOT':'iphonesimulator','SUPPORTED_PLATFORMS':'iphonesimulator','IPHONEOS_DEPLOYMENT_TARGET':'16.3',
            'SWIFT_VERSION':'5.0','CLANG_ENABLE_OBJC_ARC':'YES','CLANG_ENABLE_MODULES':'YES',
            'CLANG_CXX_LANGUAGE_STANDARD':'c++17','CLANG_CXX_LIBRARY':'libc++','GCC_C_LANGUAGE_STANDARD':'gnu11',
            'GCC_ENABLE_CPP_EXCEPTIONS':'YES','GCC_ENABLE_OBJC_EXCEPTIONS':'YES','ENABLE_TESTABILITY':'YES',
            'SWIFT_OPTIMIZATION_LEVEL':'-Onone','SWIFT_COMPILATION_MODE':'singlefile','ONLY_ACTIVE_ARCH':'YES',
            'CODE_SIGNING_ALLOWED':'NO','TARGETED_DEVICE_FAMILY':'1','DEAD_CODE_STRIPPING':'NO'}
    app_settings={'PRODUCT_NAME':'TPTriggerEditor','PRODUCT_MODULE_NAME':'TwinPaneRingChecks',
                  'PRODUCT_BUNDLE_IDENTIFIER':'com.twinpane.edge-ui-fixture','INFOPLIST_FILE':'FixtureInfo.plist',
                  'SWIFT_OBJC_BRIDGING_HEADER':'$(SRCROOT)/Inputs/stage/source/TwinPane-Bridging-Header.h',
                  'SWIFT_ACTIVE_COMPILATION_CONDITIONS':'$(inherited) TP_RING_STATE_CHECKS',
                  'GCC_PREPROCESSOR_DEFINITIONS':['$(inherited)','TP_RUNTIME_FIRST_LAUNCH_ENTRY=0','TP_RUNTIME_WINDOW_HOOK_ENTRY=0','TP_SCENE_RECEIPT_CHECKS=1'],
                  'OTHER_SWIFT_FLAGS':['$(inherited)','-Xcc','-DTP_SCENE_RECEIPT_CHECKS=1'],
                  'OTHER_LDFLAGS':['$(inherited)','-lc++'],
                  'ALWAYS_EMBED_SWIFT_STANDARD_LIBRARIES':'YES','LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/Frameworks']}
    ui_settings={'PRODUCT_NAME':'TPTriggerEditorUITests','PRODUCT_MODULE_NAME':'TPTriggerEditorUITests',
                 'PRODUCT_BUNDLE_IDENTIFIER':'com.twinpane.edge-ui-fixture.tests',
                 'GENERATE_INFOPLIST_FILE':'YES','TEST_TARGET_NAME':'TPTriggerEditor',
                 'LD_RUNPATH_SEARCH_PATHS':['$(inherited)','@executable_path/Frameworks','@loader_path/Frameworks']}
    def configs(label,settings):
        config=obj('debug-'+label,'XCBuildConfiguration',name='Debug',buildSettings=settings)
        return obj('configs-'+label,'XCConfigurationList',buildConfigurations=[config],defaultConfigurationIsVisible='0',defaultConfigurationName='Debug')
    project_configs=configs('project',common); app_configs=configs('app',app_settings); ui_configs=configs('ui',ui_settings)
    proxy=obj('app-proxy','PBXContainerItemProxy',containerPortal=ident('project'),proxyType='1',remoteGlobalIDString=app_id,remoteInfo='TPTriggerEditor')
    dependency=obj('app-dependency','PBXTargetDependency',target=app_id,targetProxy=proxy)
    obj('target-app','PBXNativeTarget',buildConfigurationList=app_configs,buildPhases=[app_phase,app_links],buildRules=[],dependencies=[],name='TPTriggerEditor',productName='TPTriggerEditor',productReference=app_product,productType='com.apple.product-type.application')
    obj('target-ui','PBXNativeTarget',buildConfigurationList=ui_configs,buildPhases=[ui_phase,ui_links],buildRules=[],dependencies=[dependency],name='TPTriggerEditorUITests',productName='TPTriggerEditorUITests',productReference=ui_product,productType='com.apple.product-type.bundle.ui-testing')
    project=obj('project','PBXProject',attributes={'BuildIndependentTargetsInParallel':'YES','LastUpgradeCheck':'1640',
                'TargetAttributes':{app_id:{'CreatedOnToolsVersion':'16.4'},ui_id:{'CreatedOnToolsVersion':'16.4','TestTargetID':app_id}}},
                buildConfigurationList=project_configs,compatibilityVersion='Xcode 14.0',developmentRegion='en',hasScannedForEncodings='0',
                knownRegions=['en','Base'],mainGroup=group,productRefGroup=products,projectDirPath='',projectRoot='',targets=[app_id,ui_id])
    pbx={'archiveVersion':'1','classes':{},'objectVersion':'56','objects':objects,'rootObject':project}
    project_dir=output/'TPTriggerEditor.xcodeproj'; project_dir.mkdir()
    (project_dir/'project.pbxproj').write_text('// !$*UTF8*$!\n'+serialize(pbx)+'\n')
    (output/'PROJECT_GRAPH.json').write_text(json.dumps(pbx,indent=2)+'\n')
    info={'CFBundleIdentifier':'$(PRODUCT_BUNDLE_IDENTIFIER)','CFBundleExecutable':'$(EXECUTABLE_NAME)',
          'CFBundleName':'$(PRODUCT_NAME)','CFBundlePackageType':'APPL','CFBundleShortVersionString':'1.0','CFBundleVersion':'1',
          'MinimumOSVersion':'16.3','LSRequiresIPhoneOS':True,'UIDeviceFamily':[1],'UILaunchScreen':{},
          'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait'],
          'UIApplicationSceneManifest':{'UIApplicationSupportsMultipleScenes':False,'UISceneConfigurations':{
              'UIWindowSceneSessionRoleApplication':[{'UISceneConfigurationName':'TPTriggerFixture','UISceneDelegateClassName':'TwinPaneRingChecks.TPTriggerFixtureSceneDelegate'}]}}}
    (output/'FixtureInfo.plist').write_bytes(plistlib.dumps(info))
    scheme=ET.Element('Scheme',LastUpgradeVersion='1640',version='1.3')
    build=ET.SubElement(scheme,'BuildAction',parallelizeBuildables='YES',buildImplicitDependencies='YES')
    entries=ET.SubElement(build,'BuildActionEntries')
    def reference(parent,target,name,product):
        ET.SubElement(parent,'BuildableReference',BuildableIdentifier='primary',BlueprintIdentifier=target,
                      BuildableName=product,BlueprintName=name,ReferencedContainer='container:TPTriggerEditor.xcodeproj')
    for target,name,product in [(app_id,'TPTriggerEditor','TPTriggerEditor.app'),(ui_id,'TPTriggerEditorUITests','TPTriggerEditorUITests.xctest')]:
        entry=ET.SubElement(entries,'BuildActionEntry',buildForTesting='YES',buildForRunning='YES' if target==app_id else 'NO',buildForProfiling='NO',buildForArchiving='NO',buildForAnalyzing='YES')
        reference(entry,target,name,product)
    action=ET.SubElement(scheme,'TestAction',buildConfiguration='Debug',selectedDebuggerIdentifier='Xcode.DebuggerFoundation.Debugger.LLDB',selectedLauncherIdentifier='Xcode.IDEFoundation.Launcher.LLDB',shouldUseLaunchSchemeArgsEnv='YES')
    testable=ET.SubElement(ET.SubElement(action,'Testables'),'TestableReference',skipped='NO',parallelizable='NO')
    reference(testable,ui_id,'TPTriggerEditorUITests','TPTriggerEditorUITests.xctest')
    reference(ET.SubElement(action,'MacroExpansion'),app_id,'TPTriggerEditor','TPTriggerEditor.app')
    launch=ET.SubElement(scheme,'LaunchAction',buildConfiguration='Debug',selectedDebuggerIdentifier='Xcode.DebuggerFoundation.Debugger.LLDB',selectedLauncherIdentifier='Xcode.IDEFoundation.Launcher.LLDB',launchStyle='0',useCustomWorkingDirectory='NO',ignoresPersistentStateOnLaunch='NO',debugDocumentVersioning='YES',allowLocationSimulation='YES')
    runnable=ET.SubElement(launch,'BuildableProductRunnable',runnableDebuggingMode='0');reference(runnable,app_id,'TPTriggerEditor','TPTriggerEditor.app')
    ET.SubElement(scheme,'AnalyzeAction',buildConfiguration='Debug')
    schemes=project_dir/'xcshareddata/xcschemes';schemes.mkdir(parents=True)
    ET.indent(scheme);ET.ElementTree(scheme).write(schemes/'TPTriggerEditor.xcscheme',encoding='utf-8',xml_declaration=True)
    manifest={'status':'GENERATED_NOT_XCODE_VALIDATED','deployment':'16.3','required_sdk':'18.5',
              'app_swift_sources':swift,'app_native_sources':native,'frameworks':frameworks,
              'input_sha256':source_manifest,'copied_test_sha256':{n:digest(tests/n) for n in required},
              'console_entry_adaptation':{'file':'ui/Tests/RingOwnedChecks.swift','change':'remove only @main attribute; never invoke main',
                                          'emitted_sha256':digest(owned)},
              'excluded_entries':['ci/CloudMain.swift'],'generator_sha256':digest(pathlib.Path(__file__)),
              'objects':len(objects),'app_target':app_id,'ui_target':ui_id}
    (output/'INPUTS.json').write_text(json.dumps(manifest,indent=2)+'\n')
    return manifest

if __name__=='__main__':
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--stage',required=True,type=pathlib.Path)
    parser.add_argument('--tests',required=True,type=pathlib.Path)
    parser.add_argument('--output',required=True,type=pathlib.Path)
    args=parser.parse_args()
    print(json.dumps(generate(args.stage,args.tests,args.output),indent=2))
