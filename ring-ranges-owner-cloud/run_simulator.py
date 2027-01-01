from pathlib import Path
import base64,difflib,hashlib,json,os,plistlib,platform,re,shutil,struct,subprocess,tarfile,tempfile,time,traceback
D=Path(__file__).resolve().parent; O=D/'simulator-output'; O.mkdir(exist_ok=True)
B=D; F=D
sha=lambda b:hashlib.sha256(b).hexdigest()
commands=[]
def run(label,argv,**kwargs):
    started=time.monotonic(); timeout=kwargs.pop('timeout',180)
    try:
        with (O/(label+'.stdout')).open('wb') as out,(O/(label+'.stderr')).open('wb') as err:
            cp=subprocess.run(argv,stdout=out,stderr=err,timeout=timeout,**kwargs)
    except subprocess.TimeoutExpired:
        commands.append({'label':label,'argv':argv,'exit':None,'outcome':'timeout',
            'timeout_seconds':timeout,'seconds':round(time.monotonic()-started,3)})
        print(label,'timeout',flush=True)
        raise
    commands.append({'label':label,'argv':argv,'exit':cp.returncode,'outcome':'returned','seconds':round(time.monotonic()-started,3)})
    print(label,cp.returncode,flush=True)
    if cp.returncode: raise RuntimeError(f'{label} exit={cp.returncode}; see captured diagnostics')
    return (O/(label+'.stdout')).read_text()
def run_touch_suite():
    # Single invocation on the same booted simulator, separate unmodified app sources.
    ui_tools = D/'edge-xcuitest'
    ui_project = O/'edge-ui-project'
    ui_results = O/'edge-ui-results'
    run('edge-ui-generate', ['python3', str(ui_tools/'generate_project.py'), '--stage', str(ui_stage),
        '--tests', str(D/'tests'), '--output', str(ui_project)])
    run('edge-ui-static-contract', ['python3', str(ui_tools/'verify_project.py'), str(ui_project)])
    run('edge-ui-real-touch', ['python3', str(ui_tools/'run_xcuitest.py'),
        '--project', str(ui_project/'TPTriggerEditor.xcodeproj'), '--output', str(ui_results),
        '--destination-id', udid, '--execute'], timeout=2100)
    ui_result = json.loads((ui_results/'RESULT.json').read_text())
    assert ui_result['status'] == 'SIX_REAL_XCUITESTS_PASSED_NOT_DEVICE_ACCEPTANCE', ui_result
    result['edge_ui'] = ui_result

result={'status':'SIMULATOR_NOT_RUN','product_signing':False,'device_access':False}
ui_started=False
try:
    m=json.loads((B/'INPUT_MANIFEST.json').read_text());a=json.loads((B/'ARCHIVE.json').read_text())
    data=base64.b64decode(''.join(p.read_text().strip() for p in sorted(B.glob('twinpane-stage.tar.gz.b64.*'))),validate=True)
    assert sha(data)==a['sha256']
    archive=O/'original-source.tar.gz';archive.write_bytes(data)
    root=Path(tempfile.mkdtemp(prefix='TwinPaneSimCloud-'));S=root/'stage'
    with tarfile.open(archive,'r:gz') as z:
        for member in z.getmembers():
            p=Path(member.name);assert member.isfile() and not p.is_absolute() and '..' not in p.parts
            dest=root/p;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(z.extractfile(member).read())
    assert len(m['stage_files'])==124 and {str(p.relative_to(S)) for p in S.rglob('*') if p.is_file()}==set(m['stage_files'])
    for n,h in m['stage_files'].items(): assert sha((S/n).read_bytes())==h,n
    # Preserve the exact unadapted source for the separate, long-lived UI-test app.
    ui_stage = root/'edge-ui-source'
    shutil.copytree(S, ui_stage)
    test=S/'ui/Tests/RingOwnedChecks.swift';original=test.read_text()
    replacements=[('@main\n',''),('static func main() throws {','static func run() throws -> Int {'),
        ('CommandLine.arguments[1]','FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path'),
        ('        print("RING_OWNED_SWIFT_CHECKS_PASS count=\\(count) realSwift=true canvasHitTests=true hooks=false")',
         '        print("RING_OWNED_SWIFT_CHECKS_PASS count=\\(count) realSwift=true canvasHitTests=true hooks=false")\n        return count')]
    transformed=original
    for before,after in replacements:
        assert transformed.count(before)==1,before
        transformed=transformed.replace(before,after)
    test.write_text(transformed)
    (O/'TEST_ADAPTATION.diff').write_text(''.join(difflib.unified_diff(original.splitlines(True),transformed.splitlines(True),fromfile='original',tofile='simulator-entry-only')))
    test_hashes=json.loads((D/'TEST_INPUTS_SHA256.json').read_text())
    for n,h in test_hashes.items():assert sha((D/n).read_bytes())==h,n
    assert 'tests/check_settings_ui.py' in test_hashes
    run('settings-ui-source-contract', ['python3', str(D/'tests/check_settings_ui.py'), '--stage', str(S)])
    # Test-only transparent observer: no state setters, identity resets or layout replacements.
    observed_root=S/'ui/TPSettingsRoot.swift';original_root=observed_root.read_text()
    anchor='            .background(TPSettingsPaint.background)'
    assert original_root.count(anchor)==1
    observed_text=original_root.replace(anchor,
        '            .background(TPSettingsVisualProbe(themeIndex: sessionTheme.index))\n'+
        '            .background(TPSettingsRenderObservationView(incomingPage: incoming.page.rawValue, incomingRevision: incoming.revision, acceptedPage: snapshot.page.rawValue, acceptedRevision: snapshot.revision))\n'+anchor)
    observed_root.write_text(observed_text)
    (O/'RENDER_OBSERVATION_ADAPTATION.diff').write_text(''.join(difflib.unified_diff(original_root.splitlines(True),observed_text.splitlines(True),fromfile='production-root',tofile='transparent-read-only-probe')))
    shutil.copyfile(D/'CloudMain.swift',S/'CloudMain.swift')
    shutil.copyfile(D/'tests/TPApplicationShortcutChecks.swift',S/'TPApplicationShortcutChecks.swift')
    shutil.copyfile(D/'tests/TPRenderedDirectoryCheck.swift',S/'TPRenderedDirectoryCheck.swift')
    extra_swift = ['TPSettingsVisualChecks.swift', 'TPEdgeRangeChecks.swift', 'TPRingShortcutChecks.swift', 'TPCardGestureChecks.swift']
    extra_swift += ['TPKeyboardLifecycleChecks.swift', 'TPGesturePortChecks.swift', 'TPCardHandleUIKitChecks.swift', 'TPCardCornerChecks.swift', 'TPMiniPortChecks.swift', 'TPAnimationUIKitChecks.swift', 'TPTriggerBasisUIKitChecks.swift']
    for name in extra_swift:
        assert 'tests/'+name in test_hashes
        shutil.copyfile(D/'tests'/name,S/name)
    script=(S/'run-state-tests.sh').read_text();assert sha(script.encode())==m['stage_files']['run-state-tests.sh']
    assert script.count('command -v ldid >/dev/null\n')==1
    script=script.split('command -v ldid >/dev/null\n')[0]
    assert script.count('. ./build-target.sh\n')==1
    script=script.replace('. ./build-target.sh\n','. ./build-target.sh\nTARGET="$TP_SIM_TARGET"\nexport TARGET\nprintf "SIMULATOR_TARGET=%s\\n" "$TARGET"\n')
    anchor='  ui/Tests/TPSettingsBackendChecks.swift ui/Tests/TPApplicationOverridesChecks.swift ui/Tests/RingOwnedChecks.swift \\\n  -emit-object'
    assert script.count(anchor)==1
    additional = ' '.join(['CloudMain.swift', 'TPApplicationShortcutChecks.swift',
                           'TPRenderedDirectoryCheck.swift', *extra_swift])
    # Simulator state host only. No release or XCUITest target receives this macro.
    assert script.count('-D TP_RING_STATE_CHECKS') == 1
    script = script.replace('-D TP_RING_STATE_CHECKS', '-D TP_RING_STATE_CHECKS -D TP_NATIVE_FIRST_MOUNT_TEST')
    script=script.replace(anchor,anchor.replace('RingOwnedChecks.swift','RingOwnedChecks.swift '+additional,1))
    sdk=run('sdk',['xcrun','--sdk','iphonesimulator','--show-sdk-path']).strip()
    version=run('sdk-version',['xcrun','--sdk','iphonesimulator','--show-sdk-version']).strip();assert version=='18.5',version
    clang=run('clang',['xcrun','--sdk','iphonesimulator','--find','clang']).strip();tool=Path(clang).parent
    arch=platform.machine();assert arch in ('x86_64','arm64'),arch
    target=f'{arch}-apple-ios16.3-simulator'
    # Timestamp the original shell commands; keep flags, inputs and exit checks intact.
    for anchor, phase in [('/usr/bin/clang -target "$TARGET" -isysroot "$SDK" -O2 -c', 'geometry'),
                          ('/usr/bin/clang -target "$TARGET" -isysroot "$SDK" -O2 -fobjc-arc', 'material'),
                          ('  /usr/bin/clang++ -target', 'native:$COMPONENT'),
                          ('/usr/bin/swiftc -target "$TARGET" -sdk "$SDK" -module-cache-path', 'swift-wmo'),
                          ('test -s build/state-tests/TwinPaneStateSwift.o', 'object-check'),
                          ('test -s build/state-tests/RingOwnedChecks', 'link-check')]:
        assert script.count(anchor)==1,anchor
        script=script.replace(anchor, f'echo "TP_SIM_PHASE $(/bin/date +%s) {phase}"\n'+anchor)
    script=script.replace('/usr/bin/clang++',str(tool/'clang++')).replace('/usr/bin/clang ',clang+' ').replace('/usr/bin/swiftc',str(tool/'swiftc'))
    (S/'test-simulator.sh').write_text(script);(O/'GENERATED_SCRIPT.sh').write_text(script)
    run('xcode',['xcodebuild','-version']);run('swift',[str(tool/'swiftc'),'--version'])
    run('compile',['sh','test-simulator.sh'],cwd=S,env={**os.environ,'SDK':sdk,'TP_MIN_IOS':'16.3','TP_SIM_TARGET':target,'PATH':str(tool)+':'+os.environ['PATH']},timeout=900)
    app=O/'TwinPaneChecks.app';app.mkdir();executable=app/'TwinPaneChecks'
    shutil.copyfile(S/'build/state-tests/RingOwnedChecks',executable);executable.chmod(0o755)
    plist={'CFBundleIdentifier':'com.twinpane.cloud-state-checks','CFBundleExecutable':'TwinPaneChecks','CFBundleName':'TwinPaneChecks','CFBundlePackageType':'APPL','CFBundleShortVersionString':'1.0','CFBundleVersion':'1','MinimumOSVersion':'16.3','LSRequiresIPhoneOS':True,'UIDeviceFamily':[1],'UILaunchScreen':{},'UIApplicationSceneManifest':{'UIApplicationSupportsMultipleScenes':False,'UISceneConfigurations':{'UIWindowSceneSessionRoleApplication':[{'UISceneConfigurationName':'TwinPaneCloud','UISceneDelegateClassName':'TwinPaneRingChecks.CloudTestSceneDelegate'}]}}}
    (app/'Info.plist').write_bytes(plistlib.dumps(plist,sort_keys=True))
    run('codesign-simulator-shell',['codesign','--force','--sign','-',str(app)])
    runtime_info=json.loads(run('runtimes',['xcrun','simctl','list','runtimes','--json']))
    runtimes=[r for r in runtime_info['runtimes'] if r.get('isAvailable') and r['version']=='18.5' and r['identifier'].startswith('com.apple.CoreSimulator.SimRuntime.iOS-')]
    assert len(runtimes)==1,runtime_info;runtime=runtimes[0]
    types=json.loads(run('device-types',['xcrun','simctl','list','devicetypes','--json']))['devicetypes']
    device_type=next(t for t in types if t['name']=='iPhone 16')
    udid=run('create',['xcrun','simctl','create','TwinPaneCloudChecks',device_type['identifier'],runtime['identifier']]).strip()
    result.update({'simulatorUDID':udid,'runtime':runtime,'target':target,'sdk_version':version})
    run('boot',['xcrun','simctl','boot',udid]);run('bootstatus',['xcrun','simctl','bootstatus',udid,'-b'],timeout=480)
    run('install',['xcrun','simctl','install',udid,str(app)])
    container=Path(run('container',['xcrun','simctl','get_app_container',udid,plist['CFBundleIdentifier'],'data']).strip())
    documents=container/'Documents'
    if not container.is_absolute() or not container.is_dir():raise RuntimeError('Missing simulator data container')
    receipt=documents/'cloud-result.json';trace=documents/'checks.stdout'
    if receipt.exists() or trace.exists():raise RuntimeError('Unexpected prior test output in fresh simulator')
    started=time.monotonic()
    try:
        run('launch',['xcrun','simctl','launch',udid,plist['CFBundleIdentifier']],timeout=180)
        deadline=time.monotonic()+240
        while not receipt.is_file():
            if time.monotonic()>=deadline:raise TimeoutError('No atomic cloud-result.json within 240s of launch')
            time.sleep(0.5)
    finally:
        result['launch_to_collection_seconds']=round(time.monotonic()-started,3)
        if trace.is_file():
            progress=trace.read_bytes();(O/'checks.stdout').write_bytes(progress)
            result['last_progress']=progress.decode('utf-8',errors='replace').splitlines()[-3:]
            print('Last simulator progress',result['last_progress'],flush=True)
        if receipt.is_file():shutil.copyfile(receipt,O/'SIMULATOR_RECEIPT.json')
        for name in [f'{group}-{i}.png' for group in ('motion','baseline','flat') for i in range(11)]+[
            'carrier-circle.png','carrier-half.png','carrier-quarter.png',
            'carrier-setting-320.png','carrier-setting-393.png','directory-320.png','directory-393.png',
            'settings-refined-home.png', 'settings-refined-reopened.png',
            'settings-application-connected.png', 'settings-application-unavailable.png',
            'settings-accessibility-unavailable.png',
            'owned-settings-shortcuts.png','owned-settings-directory.png','render-directory-observation.json',
            'editor-both.png','editor-left.png',
            'corner-zero-first.png','corner-zero-repeat.png','corner-zero-fresh.png']:
            if (documents/name).is_file():shutil.copyfile(documents/name,O/name)
    raw=(O/'SIMULATOR_RECEIPT.json').read_bytes()
    # RingOwnedChecks adds 11 launch-background assertions to the prior 945;
    # the separate 136 edge cases and 9/12 restart fixtures are not folded into it.
    r=json.loads(raw)
    # Emit a bounded test receipt before diagnostics and the separate XCUI suite.
    print('TP_STATE_RECEIPT',sha(raw),json.dumps([r.get('status'),str(r.get('error',''))[:600]],ensure_ascii=False),flush=True)
    for row in r.get('checksOutput','').splitlines():
        if row.startswith(('TWINPANE_BANNER_RETURN ','TWINPANE_REJECT_','TWINPANE_REVEAL_FAILURE ','TWINPANE_NO_TAP sample failed=')):
            print('TP_STATE_TRACE',json.dumps(row[:480],ensure_ascii=False),flush=True)
    assert r['status']=='REAL_IOS_SIMULATOR_STATE_ASSERTIONS_PASS' and r['assertions']==956 and r['mainThread'] and r['simulator'],r
    assert r['bundleID']==plist['CFBundleIdentifier'],r
    assert r['systemVersion']=='18.5',r
    assert r['initialCompletionChecks']==26,r
    assert r['entryOwnerChecks']==17,r
    assert r['activeSceneBootstrapUIKitCheck'] is True,r
    assert r['settingsOpenCloseReopenUIKitCheck'] is True,r
    assert r['settingsVisualChecks'] == 16,r
    assert r['checksOutput'].splitlines().count('TWINPANE_SETTINGS_VISUAL_PASS count=16 actualUIKit=true runtimeConsumers=false visualParity=false') == 1
    for name in ['settings-refined-home', 'settings-refined-reopened', 'settings-application-connected',
                 'settings-application-unavailable', 'settings-accessibility-unavailable']:
        assert (O/(name+'.png')).is_file(), name
    assert (O/'settings-refined-home.png').read_bytes() != (O/'settings-refined-reopened.png').read_bytes(), 'Theme did not change visible pixels'
    visible=json.loads((O/'render-directory-observation.json').read_text())
    assert visible['status']=='RENDERED_SYSTEM_DIRECTORY_PASS',visible
    assert visible['source']=='actualUIKitPixelsVisionOCR' and visible['storePage']=='system',visible
    assert visible['storeRevision']==visible['expectedRevision'] and visible['renderedStateMatches'] is True,visible
    assert all(visible[k] is True for k in ('systemTitle','calendarRow','shortcutControl','filterControl')),visible
    assert not visible['wrongUserRow'] and not visible['oldGestureContent'],visible
    assert (O/'owned-settings-shortcuts.png').read_bytes()!=(O/'owned-settings-directory.png').read_bytes(), 'Stale identical directory capture'
    assert type(r['applicationShortcutChecks']) is int and r['applicationShortcutChecks'] > 0,r
    marker=f"TWINPANE_APPLICATION_SHORTCUT_CHECKS_PASS count={r['applicationShortcutChecks']} realSwift=true privateLaunch=false"
    assert r['checksOutput'].splitlines().count(marker)==1
    assert r['checksOutput'].splitlines().count('TWINPANE_SETTINGS_CYCLE_PASS actualControl=true shortcuts=2 reopen=true privateDirectory=false privateLaunch=false')==1
    assert r['checksOutput'].splitlines().count('TWINPANE_ACTIVE_SCENE_UIKIT_PASS actualHost=true actualRing=true privateDirectory=false')==1
    assert r['checksOutput'].splitlines().count('TWINPANE_ENTRY_OWNER_PASS checks=17 actualControl=true privateDirectory=false')==1
    assert r['checksOutput'].splitlines().count('TWINPANE_INITIAL_COMPLETION_PASS checks=26 substitutedSettings=true systemSuccess=false')==1
    assert (O/'checks.stdout').read_bytes()==r['checksOutput'].encode('utf-8'),'Trace differs from atomic receipt'
    lines=r['checksOutput'].splitlines()
    assert type(r['keyboardLifecycleChecks']) is int and r['keyboardLifecycleChecks']==26
    assert lines.count('TWINPANE_KEYBOARD_LIFECYCLE_PASS checks=26 actualUIKit=true realPair=false realKeyboard=false')==1
    assert type(r['keyboardRouteChecks']) is int and r['keyboardRouteChecks'] == 20
    assert lines.count('TWINPANE_KEYBOARD_ROUTE_PASS checks=20 actualUIKit=true realPair=false realKeyboard=false') == 1
    assert lines.count('TWINPANE_A59_RESTART_CANDIDATE_PASS bridge=9 receipts=12 realProcess=false realScene=false') == 1
    assert lines.count('TWINPANE_NATIVE_FIRST_FIXTURE cases=11 realScene=false routeAuthorized=false') == 1
    assert lines.count('TWINPANE_EXTERNAL_OWNER_FIXTURE cases=12 realScene=false routeAuthorized=false') == 1
    assert lines.count('TWINPANE_MIXED_SHORTCUT_PASS checks=28')==1
    assert lines.count('TWINPANE_TOOL_SEARCH_PASS checks=12')==1
    assert lines.count('TWINPANE_CATALOGUE_PASS released=24 denied=13 realActions=false')==1
    shortcut_checks = [re.fullmatch(r'TWINPANE_SYSTEM_SHORTCUT_SOURCE_CHECKS checks=(\d+) systemValuesWritten=false', line)
                       for line in lines if line.startswith('TWINPANE_SYSTEM_SHORTCUT_SOURCE_CHECKS ')]
    assert len(shortcut_checks) == 1 and shortcut_checks[0] and int(shortcut_checks[0].group(1)) > 0, shortcut_checks
    assert lines.count('TWINPANE_KEYBOARD_POSITION_PASS choices=1 toggles=3 retired=4 routeVerified=false') == 1
    assert lines.count('TWINPANE_APP_OVERRIDE_TIDY_PASS checks=14 systemRequests=false') == 1
    override_checks = [re.fullmatch(r'TWINPANE_APP_OVERRIDES_PASS checks=(\d+) keyboardBackend=false systemActivation=false', line)
                       for line in lines if line.startswith('TWINPANE_APP_OVERRIDES_PASS ')]
    assert len(override_checks) == 1 and override_checks[0] and int(override_checks[0].group(1)) >= 14, override_checks
    phases=[line for line in lines if line.startswith('TWINPANE_PHASE ')]
    assert phases==['TWINPANE_PHASE '+name for name in 'launch TPCardHandleUIKitChecks active-scene-bootstrap handles-active handles-editing handles-restored state completion entry motion hosted destination quiet-launch directory carriers settings application-shortcuts edge-ranges ring-shortcuts card-gestures TPGesturePortChecks TPCardCornerChecks TPMiniPortChecks animation-lifecycle'.split()],phases
    assert r['applicationShortcutChecks']==66 and r['edgeRangeChecks']==136 and r['cardGestureChecks']==466,r
    assert r['ringShortcutFixture'] is True
    assert r['mountedHandles']==['active','editing','restored']
    assert lines.count('TWINPANE_CARD_RELEASE_PASS combinations=16 realScene=false systemTouch=false')==1
    assert type(r['TPGesturePortChecks']) is int and r['TPGesturePortChecks']==101 and lines.count('TWINPANE_TPGesturePortChecks_PASS count=101')==1, 'TPGesturePortChecks'
    assert type(r['TPCardHandleUIKitChecks']) is int and r['TPCardHandleUIKitChecks']==2 and lines.count('TWINPANE_TPCardHandleUIKitChecks_PASS count=2')==1, 'TPCardHandleUIKitChecks'
    assert lines.count('TWINPANE_HANDLE_GROUP_PASS sameBundle=true count=2 systemTouch=false realScene=false')==1
    for four in ('false', 'true'):
        marker=f'TWINPANE_CARD_ROUNDED_CUTOUT_PASS corners=4 fourEdges={four} nativePreserved=true systemTouch=false'
        assert lines.count(marker)==1,marker
    assert type(r['TPCardCornerChecks']) is int and r['TPCardCornerChecks']==18 and lines.count('TWINPANE_TPCardCornerChecks_PASS count=18')==1, 'TPCardCornerChecks'
    assert type(r['TPMiniPortChecks']) is int and r['TPMiniPortChecks']==61 and lines.count('TWINPANE_TPMiniPortChecks_PASS count=61')==1, 'TPMiniPortChecks'
    assert lines.count('TWINPANE_NATIVE_LAYOUT_REUSE_PASS unchangedWrites=0 resized=true actualUIKit=true realScene=false')==1
    assert lines.count('TWINPANE_ANIMATION_LIFECYCLE_PASS checks=8 realScene=false systemTouch=false physicalFrameRateValidated=false')==1
    animation=r['animationLifecycle']
    assert type(animation['checks']) is int and animation['checks']==8
    assert animation['closeRetiresSynchronously'] is True and animation['completionLeavesNoVisual'] is True
    assert animation['physicalFrameRateValidated'] is False and animation['realScene'] is False and animation['systemTouch'] is False
    for marker in ('TWINPANE_A56_SCENE_HANDOFF_PASS exact=true noncurrentPreserved=true realScene=false',
                   'TWINPANE_A56_PAN_HANDOFF_PASS heldContact=true lostReset=true systemTouch=false',
                   'TWINPANE_A57_HOME_PAN_PASS noMove=false changedOnly=false began=true systemTouch=false',
                   'TWINPANE_A56_ENTRY_PASS animationClock=true physicalFrameRate=false',
                   'TWINPANE_SYSTEM_CARD_ROUTE_PASS panFixture=true systemTouch=false realScene=false',
                   'TWINPANE_QUIET_HIT_PASS button=false content=true sameCanvas=true simulatedScene=true',
                   'TWINPANE_TRIGGER_BASIS_OVERLAP_PASS directions=3 transforms=2 cardOverlap=true settingsBlocked=true systemTouch=false',
                   'TWINPANE_PASSIVE_CANVAS_HANDOFF_PASS preview=true cancel=false inverted=true realScene=false systemTouch=false',
                   'TWINPANE_CANVAS_BASIS_PASS upright=true inverted=true editorBlocked=true scaledRejected=true opaqueRoot=true systemTouch=false',
                   'TWINPANE_OPEN_RECOVERY_PASS independent=true borrowed=true noTapTimeout=true realScene=false systemTouch=false',
                   'TWINPANE_LAYERS_FIRST_PASS passive=true delayedCancel=false noModal=true fixtureLayers=true realScene=false',
                   'TWINPANE_RING_ADMISSION_PASS checks=64 systemTouch=false',
                   'TWINPANE_CLOSED_EDITOR_RING_PASS visibleBeforeUp=true partialSource=true shortcuts=2 systemTouch=false',
                   'TWINPANE_BORROWED_WINDOW_PASS rootPreserved=true restoredApps=2 transparentCenter=true localVisibleBeforeUp=true privateWindow=false',
                   'TWINPANE_EDGE_RANGES_PASS count=136 systemTouch=false',
                   'TWINPANE_RING_SHORTCUT_PASS catalog=fixture dispatch=fixture systemLaunch=false',
                   'TWINPANE_CARD_GESTURES_PASS count=466 realScene=false'):
        assert lines.count(marker)==1,marker
    pair=[(O/name).read_bytes() for name in ('editor-both.png','editor-left.png')]
    assert pair[0]!=pair[1] and all(img.startswith(b'\x89PNG\r\n\x1a\n') and struct.unpack_from('>II',img,16)==(400,800) for img in pair)
    endpoints = [line.split(' ', 1)[1] for line in lines if line.startswith('TWINPANE_DESTINATION_CASE ')]
    expected = ('reentrant-mount already-mounted same-bundle-wrong-card unheld-scene owner-changed '
                'stale-retry unsupported-action active-without-hosting not-active-presenter presenter-scene-changed '
                'scene-invalid scene-inactive content-pending client-changed wrong-action-instance reentrant-owner-change '
                'no-submit-on-rejection exact-delivery duplicate-commit parallel-submission duplicate-reply '
                'old-reply-during-new-flight retired-card-same-scene old-card-id no-late-reply-to-successor '
                'second-window-independent native-post-gate-hosting native-post-gate-inactive native-post-gate-invalid native-post-gate-client-changed native-post-gate-presenter-changed native-gate-rejected native-gate-admitted-dispatch native-local-callback request-equal-distinct request-before-submit request-other-destination request-first-only request-after-reply request-independent-same-action request-after-remount request-retired-reply request-reentrant-resolver request-initial-rejection request-no-retarget-after-error request-facade-without-host request-facade-duplicate request-no-strong-retention').split()
    assert endpoints==expected and len(endpoints)==48,endpoints
    assert lines.count('TWINPANE_OWNED_DESTINATION_PASS checks=48 simulatedScene=true')==1
    ring_line=next((line for line in r['checksOutput'].splitlines() if line.startswith('RING_OWNED_SWIFT_CHECKS_PASS ')),None)
    assert ring_line is not None and re.fullmatch(r'RING_OWNED_SWIFT_CHECKS_PASS count=\d+ realSwift=true canvasHitTests=true hooks=false',ring_line),ring_line
    assert int(re.search(r'count=(\d+)',ring_line).group(1))==r['assertions'],(ring_line,r['assertions'])
    assert len([line for line in r['checksOutput'].splitlines() if line.startswith('ORIGINAL_SETTING_BRIDGE_PASS ')])==1
    assert lines.count('ORIGINAL_LAYER_CONTENT_PASS checks=39 orderedViews=true emptyTransparent=true')==1
    assert lines.count('TWINPANE_EXISTING_WAIT_PASS simulatedScene=true')==1
    assert lines.count('TWINPANE_TERMINAL_CLOSE_PASS checks=3 localUIKit=true realScene=false')==1
    for marker in ['TWINPANE_CORNER_ARBITRATION_PASS checks=185 systemTouch=false restart=false',
                   'TWINPANE_CARD_RELEASE_PASS checks=21 systemTouch=false',
                   'TWINPANE_SETTINGS_HIT_PASS idle=true editing=true inactiveAttached=true reentrant=true cardFixture=true launcherBeatsCard=true oldButtonPasses=true reopened=true systemTouch=false',
                   'TWINPANE_CARRIER_PASS checks=112 centers=90', 'TWINPANE_RATIO_TIDY_PASS checks=14',
                   'TWINPANE_CARRIER_IMAGE name=circle rings=2 items=5',
                   'TWINPANE_CARRIER_IMAGE name=half rings=2 items=5',
                   'TWINPANE_CARRIER_IMAGE name=quarter rings=3 items=5']:
        assert lines.count(marker)==1,(marker,lines)
    carrier_rows=re.findall(r'^TWINPANE_CARRIER_SETTING width=(\d+) height=(\d+) choices=3$',r['checksOutput'],re.M)
    assert [width for width,_ in carrier_rows]==['320','393']
    for shape in ('circle','half','quarter'):
        name=f'carrier-{shape}.png'
        image=(O/name).read_bytes()
        assert image[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack_from('>II',image,16)==(720,720),name
    for width in (320,393):
        match=re.search(rf'^TWINPANE_CARRIER_SETTING width={width} height=(\d+) choices=3$',r['checksOutput'],re.M)
        assert match,width
        name=f'carrier-setting-{width}.png'
        image=(O/name).read_bytes()
        assert image[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack_from('>II',image,16)==(width*2,int(match.group(1))*2),name
        match=re.search(rf'^TWINPANE_DIRECTORY_ROWS width={width} height=(\d+) samples=3$',r['checksOutput'],re.M)
        assert match,width
        name=f'directory-{width}.png'
        image=(O/name).read_bytes()
        assert image[:8]==b'\x89PNG\r\n\x1a\n' and struct.unpack_from('>II',image,16)==(width*2,int(match.group(1))*2),name
    assert all((O/f'{prefix}-{idx}.png').is_file() for prefix in ('motion','baseline','flat') for idx in range(11))
    for name in ('owned-settings-shortcuts.png','owned-settings-directory.png'):
        image=(O/name).read_bytes()
        assert image[:8]==b'\x89PNG\r\n\x1a\n' and len(image)>10000,name
        width,height=struct.unpack_from('>II',image,16)
        assert width>300 and height>600,(name,width,height)
    preferences=container/'Documents/preferences.json';shutil.copyfile(preferences,O/'preferences.json')
    shutil.copyfile(S/'build/state-tests/TPGeometry.o',O/'TPGeometry.o')
    run('macho',['otool','-hv','-l',str(executable)])
    unchanged={n:h for n,h in m['stage_files'].items() if n not in ('ui/Tests/RingOwnedChecks.swift','ui/TPSettingsRoot.swift')}
    assert sha((S/'ui/TPSettingsRoot.swift').read_bytes())==sha(observed_text.encode())
    for n,h in unchanged.items():assert sha((S/n).read_bytes())==h,n
    (O/'BEFORE_UI.json').write_text(json.dumps({
        'status':'STATE_VERIFIED_UI_PENDING', 'utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),
        'receipt_sha256':sha(raw), 'stage_seal':m['stage_seal_sha256'], 'simulatorUDID':udid,
        'commands':[{k:c[k] for k in ('label','seconds','exit')} for c in commands]
    },indent=2)+'\n')
    ui_started=True
    run_touch_suite()
    result.update({'status':'REAL_IOS_SIMULATOR_STATE_ASSERTIONS_PASS','receipt':r,'original_stage_sources_verified':m['stage_files'],
        'other_stage_inputs_unchanged':unchanged,'render_observation_original_sha256':sha(original_root.encode()),'render_observation_adapted_sha256':sha(observed_text.encode()),'original_test_sha256':sha(original.encode()),'adapted_test_sha256':sha(transformed.encode()),
        'assertions_changed':True,'harness_sha256':sha((D/'CloudMain.swift').read_bytes()),'simulator_shell_adhoc_signed':True,'not_arm64e_runtime_validation':True})
except Exception as error:
    print('TP_STATE_STOP',type(error).__name__,'line',traceback.extract_tb(error.__traceback__)[-1].lineno,'touchStarted',ui_started,flush=True)
    result.update({'status':'CLOUD_SIMULATOR_FAILED_NO_AUTO_RETRY','error':repr(error)})
    (O/'exception.txt').write_text(traceback.format_exc())
    # Diagnose only this cloud simulator. Never relaunch, restart or declare success here.
    boundary={'original_error':repr(error),'commands_before_diagnostics':list(commands),
        'simulatorUDID':result.get('simulatorUDID'),'diagnostic_errors':{}}
    if result.get('simulatorUDID'):
        probe_udid=result['simulatorUDID']
        probes=[('failure-processes',['xcrun','simctl','spawn',probe_udid,'launchctl','list']),
            ('failure-system-log',['xcrun','simctl','spawn',probe_udid,'log','show','--last','2m',
                '--style','compact','--predicate',
                'process == "TwinPaneChecks" OR process == "SpringBoard" OR process == "runningboardd"'])]
        for label,argv in probes:
            try:
                run(label,argv,timeout=25)
            except (RuntimeError,subprocess.TimeoutExpired) as diagnostic_error:
                boundary['diagnostic_errors'][label]=repr(diagnostic_error)
        if 'documents' in locals():
            boundary['documents_exist']=documents.is_dir()
            boundary['trace_exists']=(documents/'checks.stdout').is_file()
            boundary['receipt_exists']=(documents/'cloud-result.json').is_file()
            if boundary['trace_exists']:
                shutil.copyfile(documents/'checks.stdout',O/'checks.stdout')
            if boundary['receipt_exists']:
                shutil.copyfile(documents/'cloud-result.json',O/'SIMULATOR_RECEIPT.json')
        result['failure_boundary']=boundary
        (O/'FAILURE_BOUNDARY.json').write_text(json.dumps(boundary,indent=2)+'\n')
    # Do not lose independent touch evidence if a state assertion fails after
    # launch. Preserve the failure and never retry either suite.
    if not ui_started and any(c['label']=='launch' and c['exit']==0 for c in commands):
        ui_started=True
        run_touch_suite()
    raise
finally:
    result['commands']=commands
    result['files']={str(p.relative_to(O)):{'bytes':p.stat().st_size,'sha256':sha(p.read_bytes())} for p in O.rglob('*') if p.is_file() and p != O/'RESULT.json'}
    (O/'RESULT.json').write_text(json.dumps(result,indent=2)+'\n')
    print(result['status'],flush=True)
