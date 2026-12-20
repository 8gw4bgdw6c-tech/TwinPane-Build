from pathlib import Path
import re, subprocess, os, json, hashlib
ROOT = Path(__file__).resolve().parents[1]
TEST = ROOT / 'tests'
STAGE = Path(os.environ.get('TP_TEST_STAGE', str(ROOT / 'stage')))
SRC = STAGE / 'native/TPRuntimeActiveSceneBootstrap.mm'

def extract(src, name):
    match = re.search(r'static\s+(?:bool|void|UIWindowScene\s*\*)\s*' + name + r'\s*\([^;]*?\)\s*\{', src)
    if not match: raise AssertionError('missing production body: ' + name)
    start = match.start(); pos = src.index('{', match.start()); depth = 0; state = 'code'
    i = pos
    while i < len(src):
        c = src[i]; n = src[i+1] if i+1 < len(src) else ''
        if state == 'code':
            if c == '/' and n == '/': state = 'line'; i += 2; continue
            if c == '/' and n == '*': state = 'block'; i += 2; continue
            if c == '"': state = 'string'
            elif c == '{': depth += 1
            elif c == '}':
                depth -= 1
                if not depth: return src[start:i+1]
        elif state == 'line':
            if c == '\n': state = 'code'
        elif state == 'block':
            if c == '*' and n == '/': state = 'code'; i += 2; continue
        elif state == 'string':
            if c == '\\': i += 2; continue
            if c == '"': state = 'code'
        i += 1
    raise AssertionError('unterminated ' + name)

def translate(body):
    body = re.sub(r'os_log_\w+\(.*?\);', '', body, flags=re.S)
    body = body.replace('Class<TPActiveSceneHost> host = (Class<TPActiveSceneHost>)NSClassFromString(@"TPRuntimeWindowHost");', 'Host *host = &hostInstance;')
    body = re.sub(r'\[NSHashTable hashTableWithOptions:\s*NSPointerFunctionsWeakMemory \| NSPointerFunctionsObjectPointerPersonality\]', '&unavailableScenes', body)
    reps = {
      '[host respondsToSelector:@selector(retireActiveScene:error:)]': 'host->retireAvailable',
      '[host respondsToSelector:@selector(bindActiveScene:error:)]': 'host->bindAvailable',
      '[host retireActiveScene:scene error:&error]': 'host->retireActiveScene(scene, &error)',
      '[host bindActiveScene:scene error:&error]': 'host->bindActiveScene(scene, &error)',
      '[gUnavailableScenes containsObject:scene]': 'isUnavailable(scene)',
      '[gUnavailableScenes removeObject:scene]': 'gUnavailableScenes->erase(scene)',
      '[gUnavailableScenes addObject:scene]': 'gUnavailableScenes->insert(scene)',
      '[NSThread isMainThread]': 'true',
      '[rawScene isKindOfClass:UIWindowScene.class]': 'rawScene->isWindow',
      'dispatch_async(dispatch_get_main_queue(), ^{': 'pending.push_back([] {',
      'UIApplication.sharedApplication': '&applicationInstance',
      'application.connectedScenes': 'application->connectedScenes',
      'scene.activationState': 'scene->activationState',
      'UISceneActivationStateForegroundActive': '1',
      'NSString *': 'const char *', 'NSError *': 'Error *',
      'UIWindowScene *': 'Scene *', 'UIApplication *': 'Application *', 'UIScene *': 'Scene *',
      ' in application->connectedScenes': ' : application->connectedScenes',
      'nil': 'nullptr', '@"': '"',
    }
    for old,new in reps.items(): body = body.replace(old,new)
    assert not any(x in body for x in ('@selector', '@"', '[host ', 'NSHashTable', 'dispatch_async', ' in application'))
    return body

names = ['TPSceneIsConnected','TPSceneIsUsable','TPSelectActiveScene', 'TPQueueActiveSceneReconcile',
         'TPRequestRetireExactScene','TPReconcileActiveSceneOnce','TPReconcileActiveScene','TPSceneLifecycleChanged']
raw = SRC.read_text()
parts = [translate(extract(raw,n)) for n in names]
program = (TEST/'native_shim.cpp').read_text() + '\nstatic void TPReconcileActiveScene(const char *reason);\n' + '\n\n'.join(parts) + '\n' + (TEST/'native_cases.cpp').read_text()
(TEST/'extracted_native.cpp').write_text(program)
(TEST/'tmp').mkdir(exist_ok=True)
env = dict(os.environ, TMPDIR=str(TEST/'tmp'))
results = []
for opt in ('O0','O2'):
    binary = TEST/('native_'+opt)
    command = ['g++','-std=c++17','-'+opt,'-Wall','-Wextra','-Werror','-Wno-unused-parameter','-I'+str(STAGE/'native'),str(TEST/'extracted_native.cpp'),'-o',str(binary)]
    compile_run = subprocess.run(command, text=True, capture_output=True, env=env)
    (TEST/(opt+'.compile.log')).write_text(compile_run.stdout+compile_run.stderr)
    assert compile_run.returncode == 0, compile_run.stderr
    run = subprocess.run([str(binary)],text=True,capture_output=True)
    (TEST/(opt+'.stdout')).write_text(run.stdout+run.stderr)
    results.append({'command':command,'compile_exit':compile_run.returncode,'run_exit':run.returncode,'output':run.stdout})
    print(opt, run.stdout.strip(), 'exit='+str(run.returncode))
    assert run.returncode == 0, run.stderr
(TEST/'TEST_RESULTS.json').write_text(json.dumps(results,indent=2)+'\n')
