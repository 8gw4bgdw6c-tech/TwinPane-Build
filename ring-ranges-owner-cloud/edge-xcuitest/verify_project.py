#!/usr/bin/env python3
"""Independent structural/source contract checks; never invokes Xcode/compiler."""
import argparse, ast, json, pathlib, plistlib, re
from xml.etree import ElementTree as ET
p=argparse.ArgumentParser();p.add_argument('directory',type=pathlib.Path);a=p.parse_args();d=a.directory
checks=[]
def check(name,value):
    checks.append({'name':name,'passed':bool(value)})
    if not value: raise AssertionError(name)
# Parse the emitted OpenStep syntax independently of the generator.
raw=(d/'TPTriggerEditor.xcodeproj/project.pbxproj').read_text().split('\n',1)[1]
tokens=re.findall(r'"(?:[^"\\]|\\.)*"|[{}()=;,]',raw);index=0
residue=re.sub(r'"(?:[^"\\]|\\.)*"|[{}()=;,]|\s+','',raw)
check('openstep_no_unparsed_bytes',not residue)
def take(expected=None):
    global index
    token=tokens[index];index+=1
    if expected is not None and token!=expected: raise AssertionError((expected,token))
    return token
def value():
    if tokens[index]=='{':
        take('{');result={}
        while tokens[index]!='}':
            key=json.loads(take());take('=');result[key]=value();take(';')
        take('}');return result
    if tokens[index]=='(':
        take('(');result=[]
        while tokens[index]!=')': result.append(value());take(',')
        take(')');return result
    return json.loads(take())
graph=value();check('openstep_complete_parse',index==len(tokens))
check('openstep_equals_graph',graph==json.loads((d/'PROJECT_GRAPH.json').read_text()))
o=graph['objects'];project=o[graph['rootObject']]
check('two_native_targets',len(project['targets'])==2 and all(o[x]['isa']=='PBXNativeTarget' for x in project['targets']))
app,ui=[o[x] for x in project['targets']]
check('app_product',app['productType']=='com.apple.product-type.application')
check('uitest_product',ui['productType']=='com.apple.product-type.bundle.ui-testing')
check('uitest_depends_exact_app',len(ui['dependencies'])==1 and o[ui['dependencies'][0]]['target']==project['targets'][0])
def settings(target):return o[o[target['buildConfigurationList']]['buildConfigurations'][0]]['buildSettings']
check('uitest_test_target_name',settings(ui)['TEST_TARGET_NAME']==app['name'])
common=o[o[project['buildConfigurationList']]['buildConfigurations'][0]]['buildSettings']
check('deployment_16_3_simulator',common['IPHONEOS_DEPLOYMENT_TARGET']=='16.3' and common['SDKROOT']=='iphonesimulator')
check('console_module_preserved',settings(app)['PRODUCT_MODULE_NAME']=='TwinPaneRingChecks')
check('native_entry_suppressed',all(x in settings(app)['GCC_PREPROCESSOR_DEFINITIONS'] for x in ['TP_RUNTIME_FIRST_LAUNCH_ENTRY=0','TP_RUNTIME_WINDOW_HOOK_ENTRY=0','TP_SCENE_RECEIPT_CHECKS=1']))
def sources(target):
    phases=[o[x] for x in target['buildPhases'] if o[x]['isa']=='PBXSourcesBuildPhase']
    return [o[o[x]['fileRef']]['path'] for x in phases[0]['files']]
app_sources=sources(app);ui_sources=sources(ui)
check('unique_object_names',len({pathlib.Path(x).stem for x in app_sources})==len(app_sources))
entry='Inputs/stage/native/TPRuntimeSettingsEntry.mm'
alias='Inputs/stage/native/TPRuntimeSettingsEntryBridge.mm'
check('bridge_copy_exact',alias in app_sources and entry not in app_sources and (d/alias).read_bytes()==(d/entry).read_bytes())
check('test_source_not_in_app',all('UITests.swift' not in x for x in app_sources))
check('app_sources_not_in_test',ui_sources==['Inputs/fixture/TPTriggerEditorUITests.swift','Inputs/fixture/TPOuterCardUITests.swift'])
check('actual_card_fixture_in_app','Inputs/fixture/TPCardGestureFixture.swift' in app_sources)
outer=(d/'Inputs/fixture/TPOuterCardUITests.swift').read_text()
check('five_outer_tests_selected_sources',len(re.findall(r'^    func test',outer,re.M))==5)
check('single_tap_then_dock','home.tap()' in outer and '.doubleTap()' not in outer and 'mini.maxX' in outer)
check('same_window_handle_recall','testHandleFlickClosesRestoresAndRecallsHome' in outer and '"inputOff"' in outer and '"same"' in outer)
check('outer_uses_system_press_drag','source.press(forDuration:' in outer and 'withVelocity:' in outer)
check('outer_no_direct_handler_calls',not re.search(r'\.(?:receiveGesture|resetGestureState|checkHomeFullscreen|finishDrag)\(',outer))
check('cloud_main_excluded',all('CloudMain.swift' not in x for x in app_sources))
check('all_sources_exist',all((d/x).is_file() for x in app_sources+ui_sources))
check('single_swift_entry',sum(len(re.findall(r'^@main\s*$',(d/x).read_text(),re.M)) for x in app_sources if x.endswith('.swift'))==1)
scheme=ET.parse(d/'TPTriggerEditor.xcodeproj/xcshareddata/xcschemes/TPTriggerEditor.xcscheme')
refs=scheme.findall('./TestAction/Testables/TestableReference/BuildableReference')
check('shared_scheme_testable',len(refs)==1 and refs[0].get('BlueprintIdentifier')==project['targets'][1])
info=plistlib.loads((d/'FixtureInfo.plist').read_bytes())
check('independent_twinpane_domain',settings(app)['PRODUCT_BUNDLE_IDENTIFIER'].startswith('com.twinpane.'))
check('scene_delegate_module',info['UIApplicationSceneManifest']['UISceneConfigurations']['UIWindowSceneSessionRoleApplication'][0]['UISceneDelegateClassName']=='TwinPaneRingChecks.TPTriggerFixtureSceneDelegate')
ui_text=(d/ui_sources[0]).read_text()
check('actual_press_drag_source','start.press(forDuration:' in ui_text and 'thenDragTo:' in ui_text and '.adjusted(' not in ui_text)
fixture=(d/'Inputs/fixture/FixtureApp.swift').read_text()
check('fixture_has_no_exit_task','TPTriggerEditorFixture.makeIfRequested()' in fixture and 'exit(' not in fixture and 'Task {' not in fixture)
print(json.dumps({'status':'STATIC_PROJECT_CONTRACT_ONLY_NOT_XCODE_VALIDATION','checks':checks,'passed':len(checks)},indent=2))
