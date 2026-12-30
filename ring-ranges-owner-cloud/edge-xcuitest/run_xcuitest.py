#!/usr/bin/env python3
"""Cloud Mac only with --execute. Default is a non-executing command plan."""
import argparse, datetime, json, os, pathlib, platform, subprocess, sys, tempfile, time
p=argparse.ArgumentParser(description=__doc__)
p.add_argument('--project',required=True,type=pathlib.Path,help='Generated TPTriggerEditor.xcodeproj')
p.add_argument('--output',required=True,type=pathlib.Path,help='New log/result directory (must not exist)')
p.add_argument('--destination-id',help='Use existing Simulator; never shut down/delete it')
p.add_argument('--execute',action='store_true')
a=p.parse_args(); project=a.project.resolve(); out=a.output.resolve()
if not (project/'project.pbxproj').is_file(): p.error('Missing generated project')
base=['xcodebuild','-project',str(project),'-scheme','TPTriggerEditor','-configuration','Debug',
      '-sdk','iphonesimulator','-destination','id='+ (a.destination_id or '<new-iPhone16-iOS18.5-UDID>'),
      '-derivedDataPath','<new-cloud-temporary-DerivedData>','-resultBundlePath',str(out/'EdgeUI.xcresult'),
      '-parallel-testing-enabled','NO','-maximum-concurrent-test-simulator-destinations','1',
      '-only-testing:TPTriggerEditorUITests/TPTriggerEditorUITests/testRealGripDragRepublishReleaseAndReopen',
      '-only-testing:TPTriggerEditorUITests/TPOuterCardUITests/testNativePassThroughAndConsecutiveOuterGestures',
      '-only-testing:TPTriggerEditorUITests/TPOuterCardUITests/testFourCornersAndEdgeLongPressScale',
      '-only-testing:TPTriggerEditorUITests/TPOuterCardUITests/testHomeMinimizeRestoreThenClose',
      '-only-testing:TPTriggerEditorUITests/TPOuterCardUITests/testHandleFlickClosesRestoresAndRecallsHome',
      '-only-testing:TPTriggerEditorUITests/TPOuterCardUITests/testHomeFullscreenUsesExactSceneReply',
      'COMPILER_INDEX_STORE_ENABLE=NO','CODE_SIGNING_ALLOWED=NO','test']
if not a.execute:
    print(json.dumps({'status':'PLAN_ONLY_NO_XCODE_OR_SIMULATOR_CALLS','command':base,
                      'creates_simulator':not bool(a.destination_id),'required_sdk_runtime':'18.5'},indent=2));sys.exit(0)
if platform.system()!='Darwin': p.error('--execute requires a cloud Mac; never run locally in iSH')
if out.exists(): p.error('Output exists; refuse to mix prior results')
out.mkdir(parents=True)
# Compiler caches are disposable cloud build data, not evidence. Keep the full
# xcresult and command logs under out, but never hash/upload a DerivedData tree.
derived = pathlib.Path(tempfile.mkdtemp(prefix='TwinPaneOuterUI-DerivedData-'))
base[base.index('-derivedDataPath') + 1] = str(derived)
commands=[]; created=None; status='NOT_RUN'; failure=None; code=1

def run(label,argv,timeout=180):
    started=time.monotonic()
    with (out/(label+'.stdout')).open('wb') as stdout,(out/(label+'.stderr')).open('wb') as stderr:
        try: result=subprocess.run(argv,stdout=stdout,stderr=stderr,timeout=timeout,check=False)
        except subprocess.TimeoutExpired:
            commands.append({'label':label,'argv':argv,'exit':None,'timeout':timeout});raise
    commands.append({'label':label,'argv':argv,'exit':result.returncode,'seconds':round(time.monotonic()-started,3)})
    if result.returncode: raise RuntimeError(label+' failed: '+str(result.returncode))
    return (out/(label+'.stdout')).read_text()

try:
    run('xcode-version',['xcodebuild','-version'])
    listing=json.loads(run('project-list',['xcodebuild','-list','-json','-project',str(project)]))['project']
    if not {'TPTriggerEditor','TPTriggerEditorUITests'}.issubset(set(listing.get('targets',[]))) or 'TPTriggerEditor' not in listing.get('schemes',[]):
        raise RuntimeError('Generated native targets/shared scheme not recognized by Xcode')
    version=run('sdk-version',['xcrun','--sdk','iphonesimulator','--show-sdk-version']).strip()
    if version!='18.5': raise RuntimeError('Require Simulator SDK18.5, got '+version)
    devices=json.loads(run('devices',['xcrun','simctl','list','devices','available','--json']))['devices']
    runtimes=json.loads(run('runtimes',['xcrun','simctl','list','runtimes','--json']))['runtimes']
    candidates=[x for x in runtimes if x.get('isAvailable') and x.get('version')=='18.5' and '.iOS-' in x['identifier']]
    if len(candidates)!=1: raise RuntimeError('Require exactly one available iOS18.5 runtime')
    runtime=candidates[0]['identifier']
    if a.destination_id:
        if not any(x['udid']==a.destination_id for x in devices.get(runtime,[])):
            raise RuntimeError('Provided destination is not an available iOS18.5 Simulator')
        udid=a.destination_id
    else:
        types=json.loads(run('device-types',['xcrun','simctl','list','devicetypes','--json']))['devicetypes']
        matches=[x for x in types if x['name']=='iPhone 16']
        if len(matches)!=1: raise RuntimeError('Require iPhone16 device type')
        udid=run('create',['xcrun','simctl','create','TwinPaneEdgeUI-'+str(os.getpid()),matches[0]['identifier'],runtime]).strip();created=udid
        run('boot',['xcrun','simctl','boot',udid]);run('bootstatus',['xcrun','simctl','bootstatus',udid,'-b'],480)
    base[base.index('-destination')+1]='id='+udid
    run('xcodebuild-test',base,1800)
    if not (out/'EdgeUI.xcresult').is_dir(): raise RuntimeError('xcodebuild returned success without result bundle')
    summary=json.loads(run('xcresult-summary',['xcrun','xcresulttool','get','test-results','summary','--path',str(out/'EdgeUI.xcresult')]))
    expected={'totalTestCount':6,'passedTests':6,'failedTests':0,'skippedTests':0}
    if any(summary.get(key)!=value for key,value in expected.items()):
        raise RuntimeError('Expected exactly six executed, passing, non-skipped UI tests; summary schema/count mismatch')
    status='SIX_REAL_XCUITESTS_PASSED_NOT_DEVICE_ACCEPTANCE';code=0
except Exception as error:
    status='FAILED_OR_BLOCKED_NO_AUTO_RETRY';failure=repr(error)
finally:
    # Only the Simulator created by this invocation may be destroyed.
    if created:
        for label,argv in [('shutdown',['xcrun','simctl','shutdown',created]),('delete',['xcrun','simctl','delete',created])]:
            try: run(label,argv)
            except Exception as error: commands.append({'label':label,'cleanup_error':repr(error)})
    (out/'RESULT.json').write_text(json.dumps({'status':status,'failure':failure,'commands':commands,
        'xcresult':str(out/'EdgeUI.xcresult'),'derived_data':str(derived),'derived_data_archived':False,'physical_device':False,
        'finish_utc':datetime.datetime.now(datetime.timezone.utc).isoformat()},indent=2)+'\n')
print(status);sys.exit(code)
