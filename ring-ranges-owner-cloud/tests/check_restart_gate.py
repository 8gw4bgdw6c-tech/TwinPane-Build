from pathlib import Path
import os,re
R=Path(__file__).resolve().parents[1]
S=Path(os.environ.get('TP_TEST_STAGE',str(R.parent/'stage')))
n=(S/'native/TPSceneHost.mm').read_text().split('- (BOOL)requestRestartForBundleIdentifier:',1)[1].split('+ (BOOL)requestSuspendedLaunch',1)[0]
s=(S/'source/TPRuntimeWindowHost.swift').read_text()
def verify(t):
    assert 'NSObject *, NSObject *, BOOL' in t
    assert '__attribute__((objc_precise_lifetime)) NSObject *client' in t
    assert t.count('_killForReason:(NSInteger)1') == 1
    assert t.index('if (!validate(YES))') < t.index('deactivateWithTransitionContext:nil') < t.index('if (!validate(NO))') < t.index('_killForReason:(NSInteger)1')
    gate=t.split('auto validate =',1)[1].split('if (!validate(YES))',1)[0]
    pre,post=gate.split('// The retained client',1)
    assert 'if (beforeDeactivation)' in pre and all(x in pre for x in ['validateDestination:scene','unique != scene','live != client','_observerInstalled'])
    assert all(x not in post for x in ['holdsScene:', 'readActiveScene:', 'restartClientForScene:', 'unique != scene', '_observerInstalled'])
    assert all(x in post for x in ['current(scene, client, beforeDeactivation)', 'readPrimaryScene:', 'primary == scene', 'foreground == client', 'processReady()'])
    assert all(x in t for x in ['"v24@0:8@16"','"v44@0:8q16B24@28@?36"','"B16@0:8"','"@16@0:8"','"isRunning"','"isPendingExit"','"isCurrentProcess"','"rbsHandle"','!running || pendingExit || currentProcess || !handle','TPNativeSceneHostErrorSignatureMismatch'])
    assert not re.search(r'\b(pid|kill|killpg)\s*\(',t)
verify(n)
bad=[n.replace('if (beforeDeactivation) {','if (YES) {',1), n.replace('return processReady();','return YES;'), n.replace('if (!validate(NO)) return NO;',''), n.replace('foreground == client','NO'), n.replace('current(scene, client, beforeDeactivation)','YES'), n.replace('unique != scene','NO'), n.replace('live != client','NO'), n.replace('__attribute__((objc_precise_lifetime)) NSObject *client','NSObject *client')]
for i,t in enumerate(bad):
    try: verify(t)
    except (AssertionError,ValueError): continue
    raise AssertionError(f'negative control accepted: {i}')
owner=s.split('beforeSubmission: { scene, client, beforeDeactivation in',1)[1].split('}, completion:',1)[0]
common,card=owner.split('if beforeDeactivation {',1)
assert '!job.invalidated' not in common and 'job.current()' in common
assert all(x in card for x in ['!job.invalidated','card.parent === self.stack','sourceCurrent()'])
assert 'receiveRestartSource(job, invalidated: invalidated)' in s and 'receiveRestartExit(job, exited: exited)' in s
assert 'guard restart === job, job.exited, job.invalidated, !job.opening' in s
print('A59_RESTART_GATE_SOURCE_PASS negatives=8 SDKExecuted=false processExecuted=false')
